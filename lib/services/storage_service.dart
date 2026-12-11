import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class StorageService {
  static const _keywordsKey = 'radar_keywords';
  static const _platformsKey = 'radar_platforms';
  static const _statusesKey = 'radar_project_statuses';
  static const _lastRefreshKey = 'radar_last_refresh';

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  Future<List<String>> loadKeywords() async {
    final raw = (await _prefs).getStringList(_keywordsKey) ?? const [];
    return raw.map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
  }

  Future<void> saveKeywords(List<String> values) async =>
      (await _prefs).setStringList(_keywordsKey, values.map((e) => e.trim()).where((e) => e.isNotEmpty).toSet().toList());

  Future<Map<String, bool>> loadPlatforms() async {
    final raw = (await _prefs).getString(_platformsKey);
    if (raw == null) return {'کارلنسر': true, 'پونیشا': true, 'پارس‌کدرز': true};
    try {
      return Map<String, bool>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return {'کارلنسر': true, 'پونیشا': true, 'پارس‌کدرز': true};
    }
  }

  Future<void> savePlatforms(Map<String, bool> values) async =>
      (await _prefs).setString(_platformsKey, jsonEncode(values));

  Future<Map<String, String>> loadStatuses() async {
    final raw = (await _prefs).getString(_statusesKey);
    if (raw == null) return {};
    try {
      return Map<String, String>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return {};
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

  Future<DateTime?> loadLastRefresh() async {
    final value = (await _prefs).getString(_lastRefreshKey);
    return DateTime.tryParse(value ?? '');
  }

  Future<void> saveLastRefresh(DateTime time) async =>
      (await _prefs).setString(_lastRefreshKey, time.toIso8601String());
}
