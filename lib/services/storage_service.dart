import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/project_model.dart';

/// Local persistence for settings, project flags and the fetched projects.
///
/// Everything stays on the device; nothing here talks to a network.
///
/// Storage layout (`shared_preferences` keys):
/// * `radar_keywords` / `radar_platforms` — user settings
/// * `radar_project_state` — per project id: `{favorite, seen}` flags.
///   `favorite` and `seen` are **independent**: toggling one never clears
///   the other.
/// * `radar_favorites` — full snapshots of favourited projects, so they stay
///   available after they disappear from the source site.
/// * `radar_cached_projects` — last fetched list, shown instantly on launch.
/// * `radar_seen_ids` — ids of every project the user has already seen, used
///   to badge genuinely new projects with «جدید».
class StorageService {
  static const _keywordsKey = 'radar_keywords';
  static const _platformsKey = 'radar_platforms';
  static const _projectStateKey = 'radar_project_state';
  static const _legacyStatusesKey = 'radar_project_statuses';
  static const _favoritesKey = 'radar_favorites';
  static const _lastRefreshKey = 'radar_last_refresh';
  static const _cacheProjectsKey = 'radar_cached_projects';
  static const _cacheSourceStatusKey = 'radar_cached_source_status';
  static const _seenIdsKey = 'radar_seen_ids';

  static const List<String> defaultPlatforms = <String>[
    'کارلنسر',
    'پونیشا',
    'پارس‌کدرز',
    'لنسریفای',
    'پارس‌فریلنسر',
    'تایپیران',
    'کافه پروژه',
    'انجام میدم',
    'کایا',
  ];

  /// Sources that exist as chips but stay off until the user turns them on:
  /// the domain is hijacked, so its listing must never be scraped by default.
  static const List<String> disabledByDefaultPlatforms = <String>['حامی‌ورکس'];

  /// Keeps the cache well below the practical `shared_preferences` limit.
  static const int _maxCachedProjects = 240;
  static const int _maxSeenIds = 2000;

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  // ---------------------------------------------------------------------------
  // Keywords & platforms
  // ---------------------------------------------------------------------------

  Future<List<String>> loadKeywords() async {
    final raw = (await _prefs).getStringList(_keywordsKey) ?? const <String>[];
    return raw.map((value) => value.trim()).where((value) => value.isNotEmpty).toList();
  }

  Future<void> saveKeywords(List<String> values) async {
    final cleaned =
        values.map((value) => value.trim()).where((value) => value.isNotEmpty).toSet().toList();
    await (await _prefs).setStringList(_keywordsKey, cleaned);
  }

  Future<Map<String, bool>> loadPlatforms() async {
    final raw = (await _prefs).getString(_platformsKey);
    final defaults = <String, bool>{
      for (final name in defaultPlatforms) name: true,
      for (final name in disabledByDefaultPlatforms) name: false,
    };
    if (raw == null || raw.isEmpty) return defaults;
    try {
      final decoded = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      // Keep the canonical order, and add the sources that appeared in newer
      // builds. Only stored keys override the default: a key that was never
      // saved (or a brand-new source) keeps its default state, so a source
      // that must stay off cannot be enabled by an old payload.
      final result = <String, bool>{...defaults};
      for (final name in {...defaults.keys, ...decoded.keys}) {
        if (!decoded.containsKey(name)) continue;
        final value = decoded[name];
        result[name] = value is bool ? value : value.toString() == 'true';
      }
      // A source that is unavailable (hijacked domain) must stay off even
      // when an older payload enabled it: otherwise the update would silently
      // start scraping a dead/spam domain again.
      for (final name in disabledByDefaultPlatforms) {
        result[name] = false;
      }
      return result;
    } catch (_) {
      return defaults;
    }
  }

  Future<void> savePlatforms(Map<String, bool> values) async =>
      (await _prefs).setString(_platformsKey, jsonEncode(values));

  // ---------------------------------------------------------------------------
  // Project flags (favorite / seen are independent)
  // ---------------------------------------------------------------------------

  /// Raw per-project flags, keyed by project id.
  Future<Map<String, ProjectFlags>> loadProjectFlags() async {
    final prefs = await _prefs;
    final raw = prefs.getString(_projectStateKey);
    if (raw != null && raw.isNotEmpty) {
      final decoded = _decodeFlags(raw);
      if (decoded.isNotEmpty) return decoded;
    }
    // One-time migration from the old single-value status map where
    // `favorite` and `seen` overwrote each other.
    final legacy = prefs.getString(_legacyStatusesKey);
    if (legacy == null || legacy.isEmpty) return <String, ProjectFlags>{};
    final migrated = <String, ProjectFlags>{};
    try {
      Map<String, dynamic>.from(jsonDecode(legacy) as Map).forEach((id, value) {
        switch ('$value') {
          case 'favorite':
            migrated[id] = const ProjectFlags(favorite: true);
          case 'seen':
            migrated[id] = const ProjectFlags(seen: true);
        }
      });
    } catch (_) {
      return <String, ProjectFlags>{};
    }
    if (migrated.isNotEmpty) await _writeFlags(migrated);
    await prefs.remove(_legacyStatusesKey);
    return migrated;
  }

  Map<String, ProjectFlags> _decodeFlags(String raw) {
    try {
      final result = <String, ProjectFlags>{};
      Map<String, dynamic>.from(jsonDecode(raw) as Map).forEach((id, value) {
        if (value is Map) {
          final map = value.cast<String, dynamic>();
          result[id] = ProjectFlags(
            favorite: map['favorite'] == true,
            seen: map['seen'] == true,
          );
        }
      });
      return result;
    } catch (_) {
      return <String, ProjectFlags>{};
    }
  }

  Future<void> _writeFlags(Map<String, ProjectFlags> flags) async {
    final payload = <String, Map<String, bool>>{};
    flags.forEach((id, value) {
      if (value.favorite || value.seen) {
        payload[id] = <String, bool>{'favorite': value.favorite, 'seen': value.seen};
      }
    });
    await (await _prefs).setString(_projectStateKey, jsonEncode(payload));
  }

  Future<void> toggleFavorite(String id, {required bool favorite}) async {
    final flags = await loadProjectFlags();
    final current = flags[id] ?? const ProjectFlags();
    flags[id] = current.copyWith(favorite: favorite);
    await _writeFlags(flags);
  }

  Future<void> toggleSeen(String id, {required bool seen}) async {
    final flags = await loadProjectFlags();
    final current = flags[id] ?? const ProjectFlags();
    flags[id] = current.copyWith(seen: seen);
    await _writeFlags(flags);
  }

  /// Kept for API compatibility: clears both flags of one project.
  Future<void> clearProjectFlags(String id) async {
    final flags = await loadProjectFlags();
    flags.remove(id);
    await _writeFlags(flags);
  }

  // ---------------------------------------------------------------------------
  // Favourites archive
  // ---------------------------------------------------------------------------

  /// Full snapshots of favourited projects, newest first.
  Future<List<FreelanceProject>> loadFavorites() async {
    final raw = (await _prefs).getString(_favoritesKey);
    if (raw == null || raw.isEmpty) return const <FreelanceProject>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <FreelanceProject>[];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(FreelanceProject.fromJson)
          .where((project) => project.id.isNotEmpty && project.url.isNotEmpty)
          .toList(growable: false);
    } catch (_) {
      return const <FreelanceProject>[];
    }
  }

  /// Adds/refreshes favourites and drops ones the user un-starred.
  Future<void> syncFavorites({
    required List<FreelanceProject> favourites,
    required Set<String> favoriteIds,
  }) async {
    final existing = <String, FreelanceProject>{};
    for (final project in await loadFavorites()) {
      existing[project.id] = project;
    }
    // Remove un-starred projects.
    existing.removeWhere((id, _) => !favoriteIds.contains(id));
    // Refresh snapshots with the newest data we have.
    for (final project in favourites) {
      if (favoriteIds.contains(project.id)) existing[project.id] = project;
    }
    final values = existing.values.toList(growable: false);
    await (await _prefs).setString(
      _favoritesKey,
      jsonEncode(values.map((project) => project.toJson()).toList(growable: false)),
    );
  }

  // ---------------------------------------------------------------------------
  // Refresh metadata
  // ---------------------------------------------------------------------------

  Future<DateTime?> loadLastRefresh() async {
    final value = (await _prefs).getString(_lastRefreshKey);
    return DateTime.tryParse(value ?? '');
  }

  Future<void> saveLastRefresh(DateTime time) async =>
      (await _prefs).setString(_lastRefreshKey, time.toIso8601String());

  // ---------------------------------------------------------------------------
  // Seen history (for the «جدید» badge)
  // ---------------------------------------------------------------------------

  Future<Set<String>> loadSeenIds() async {
    final raw = (await _prefs).getStringList(_seenIdsKey) ?? const <String>[];
    return raw.toSet();
  }

  Future<void> saveSeenIds(Set<String> ids) async {
    final values = ids.take(_maxSeenIds).toList(growable: false);
    await (await _prefs).setStringList(_seenIdsKey, values);
  }

  // ---------------------------------------------------------------------------
  // Project cache (so the list survives restarts and offline launches)
  // ---------------------------------------------------------------------------

  Future<void> saveProjects(List<FreelanceProject> projects) async {
    final payload = projects
        .take(_maxCachedProjects)
        .map((project) => project.toJson())
        .toList(growable: false);
    await (await _prefs).setString(_cacheProjectsKey, jsonEncode(payload));
  }

  Future<List<FreelanceProject>> loadProjects() async {
    final raw = (await _prefs).getString(_cacheProjectsKey);
    if (raw == null || raw.isEmpty) return const <FreelanceProject>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <FreelanceProject>[];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(FreelanceProject.fromJson)
          .where((project) => project.url.isNotEmpty && project.title.isNotEmpty)
          .toList(growable: false);
    } catch (_) {
      return const <FreelanceProject>[];
    }
  }

  /// Caches the last known per-source state string, e.g.
  /// `{"karlancer": "مسدود توسط ضدربات (HTTP 403)"}`.
  Future<void> saveSourceStatus(Map<String, String> statuses) async =>
      (await _prefs).setString(_cacheSourceStatusKey, jsonEncode(statuses));

  Future<Map<String, String>> loadSourceStatus() async {
    final raw = (await _prefs).getString(_cacheSourceStatusKey);
    if (raw == null || raw.isEmpty) return <String, String>{};
    try {
      return Map<String, String>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return <String, String>{};
    }
  }

  /// Clears cached projects but keeps user settings, flags and favourites.
  Future<void> clearProjectCache() async {
    final prefs = await _prefs;
    await prefs.remove(_cacheProjectsKey);
    await prefs.remove(_cacheSourceStatusKey);
    await prefs.remove(_lastRefreshKey);
  }
}

/// Independent per-project flags.
class ProjectFlags {
  const ProjectFlags({this.favorite = false, this.seen = false});

  final bool favorite;
  final bool seen;

  bool get isEmpty => !favorite && !seen;

  ProjectFlags copyWith({bool? favorite, bool? seen}) =>
      ProjectFlags(favorite: favorite ?? this.favorite, seen: seen ?? this.seen);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ProjectFlags && other.favorite == favorite && other.seen == seen;

  @override
  int get hashCode => Object.hash(favorite, seen);

  @override
  String toString() => 'ProjectFlags(favorite: $favorite, seen: $seen)';
}
