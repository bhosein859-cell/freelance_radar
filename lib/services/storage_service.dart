import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/project_model.dart';

/// Local persistence for settings, project flags and the last fetched list.
///
/// Everything stays on the device; nothing here talks to a network.
class StorageService {
  static const _keywordsKey = 'radar_keywords';
  static const _platformsKey = 'radar_platforms';
  static const _statusesKey = 'radar_project_statuses';
  static const _lastRefreshKey = 'radar_last_refresh';
  static const _cacheProjectsKey = 'radar_cached_projects';
  static const _cacheSourceStatusKey = 'radar_cached_source_status';

  static const List<String> defaultPlatforms = <String>['کارلنسر', 'پونیشا', 'پارس‌کدرز'];

  /// Keeps the cache well below the practical `shared_preferences` limit.
  static const int _maxCachedProjects = 240;

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  // ---------------------------------------------------------------------------
  // Keywords & platforms
  // ---------------------------------------------------------------------------

  Future<List<String>> loadKeywords() async {
    final raw = (await _prefs).getStringList(_keywordsKey) ?? const <String>[];
    return raw.map((value) => value.trim()).where((value) => value.isNotEmpty).toList();
  }

  Future<void> saveKeywords(List<String> values) async {
    final cleaned = values.map((value) => value.trim()).where((value) => value.isNotEmpty).toSet().toList();
    await (await _prefs).setStringList(_keywordsKey, cleaned);
  }

  Future<Map<String, bool>> loadPlatforms() async {
    final raw = (await _prefs).getString(_platformsKey);
    final defaults = <String, bool>{for (final name in defaultPlatforms) name: true};
    if (raw == null || raw.isEmpty) return defaults;
    try {
      final decoded = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      // Keep the canonical order and add sources that appeared in newer builds.
      final result = <String, bool>{for (final name in defaultPlatforms) name: defaults[name]!};
      decoded.forEach((key, value) {
        result[key] = value is bool ? value : value.toString() == 'true';
      });
      return result;
    } catch (_) {
      return defaults;
    }
  }

  Future<void> savePlatforms(Map<String, bool> values) async =>
      (await _prefs).setString(_platformsKey, jsonEncode(values));

  // ---------------------------------------------------------------------------
  // Project flags
  // ---------------------------------------------------------------------------

  Future<Map<String, String>> loadStatuses() async {
    final raw = (await _prefs).getString(_statusesKey);
    if (raw == null || raw.isEmpty) return <String, String>{};
    try {
      return Map<String, String>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return <String, String>{};
    }
  }

  Future<void> setProjectStatus(String id, String status) async {
    final statuses = await loadStatuses();
    if (status.isEmpty) {
      statuses.remove(id);
    } else {
      statuses[id] = status;
    }
    await (await _prefs).setString(_statusesKey, jsonEncode(statuses));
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

  /// Clears cached projects but keeps user settings and flags.
  Future<void> clearProjectCache() async {
    final prefs = await _prefs;
    await prefs.remove(_cacheProjectsKey);
    await prefs.remove(_cacheSourceStatusKey);
    await prefs.remove(_lastRefreshKey);
  }
}
