import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:freelance_radar/models/project_model.dart';
import 'package:freelance_radar/services/storage_service.dart';

FreelanceProject _project(String id, {String? title}) => FreelanceProject(
      id: id,
      sourceKey: 'karlancer',
      sourceName: 'کارلنسر',
      title: title ?? 'پروژهٔ $id',
      url: 'https://www.karlancer.com/projects/p-$id',
      budget: '۱٬۰۰۰٬۰۰۰ تومان',
      postedAt: DateTime.utc(2025, 12, 10),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late StorageService storage;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    storage = StorageService();
  });

  group('favorite / seen are independent', () {
    test('marking favourite does not clear seen', () async {
      await storage.toggleSeen('p1', seen: true);
      await storage.toggleFavorite('p1', favorite: true);

      final flags = await storage.loadProjectFlags();
      expect(flags['p1']!.favorite, isTrue);
      expect(flags['p1']!.seen, isTrue);
    });

    test('marking seen does not clear favourite', () async {
      await storage.toggleFavorite('p1', favorite: true);
      await storage.toggleSeen('p1', seen: true);
      // Toggling seen off again must keep the favourite flag.
      await storage.toggleSeen('p1', seen: false);

      final flags = await storage.loadProjectFlags();
      expect(flags['p1']!.favorite, isTrue);
      expect(flags['p1']!.seen, isFalse);
    });

    test('un-favouriting keeps the seen flag', () async {
      await storage.toggleSeen('p2', seen: true);
      await storage.toggleFavorite('p2', favorite: true);
      await storage.toggleFavorite('p2', favorite: false);

      final flags = await storage.loadProjectFlags();
      expect(flags['p2']!.favorite, isFalse);
      expect(flags['p2']!.seen, isTrue);
    });

    test('flags of different projects never leak into each other', () async {
      await storage.toggleFavorite('a', favorite: true);
      await storage.toggleSeen('b', seen: true);

      final flags = await storage.loadProjectFlags();
      expect(flags['a'], const ProjectFlags(favorite: true));
      expect(flags['b'], const ProjectFlags(seen: true));
    });

    test('clearing both flags removes the entry', () async {
      await storage.toggleFavorite('c', favorite: true);
      await storage.toggleSeen('c', seen: true);
      await storage.toggleFavorite('c', favorite: false);
      await storage.toggleSeen('c', seen: false);
      expect(await storage.loadProjectFlags(), isEmpty);
    });
  });

  group('migration from the legacy single-status map', () {
    test('favorite/seen values are split into independent flags', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'radar_project_statuses': '{"old-fav":"favorite","old-seen":"seen"}',
      });
      final migrated = await StorageService().loadProjectFlags();
      expect(migrated['old-fav'], const ProjectFlags(favorite: true));
      expect(migrated['old-seen'], const ProjectFlags(seen: true));
    });
  });

  group('favourites archive', () {
    test('keeps snapshots of favourites and drops un-starred ones', () async {
      final first = _project('1');
      final second = _project('2');
      await storage.syncFavorites(
        favourites: <FreelanceProject>[first, second],
        favoriteIds: <String>{'1', '2'},
      );
      expect((await storage.loadFavorites()).length, 2);

      await storage.syncFavorites(
        favourites: <FreelanceProject>[],
        favoriteIds: <String>{'2'},
      );
      final remaining = await storage.loadFavorites();
      expect(remaining.single.id, '2');
      expect(remaining.single.url, second.url);
    });

    test('a favourite survives after the project disappears from the site', () async {
      final favourite = _project('keep');
      await storage.syncFavorites(
        favourites: <FreelanceProject>[favourite],
        favoriteIds: <String>{'keep'},
      );
      // New refresh returns nothing for this source; the archive keeps it.
      await storage.saveProjects(const <FreelanceProject>[]);
      final archived = await storage.loadFavorites();
      expect(archived.single.title, favourite.title);
    });

    test('refreshing a favourite updates its snapshot', () async {
      await storage.syncFavorites(
        favourites: <FreelanceProject>[_project('3', title: 'قدیمی')],
        favoriteIds: <String>{'3'},
      );
      await storage.syncFavorites(
        favourites: <FreelanceProject>[_project('3', title: 'به‌روز')],
        favoriteIds: <String>{'3'},
      );
      final archived = await storage.loadFavorites();
      expect(archived.single.title, 'به‌روز');
    });
  });

  group('project cache & seen history', () {
    test('projects round-trip through the cache', () async {
      await storage.saveProjects(<FreelanceProject>[_project('x')]);
      final cached = await storage.loadProjects();
      expect(cached.single.id, 'x');
      expect(cached.single.budget, '۱٬۰۰۰٬۰۰۰ تومان');
      expect(cached.single.postedAt, DateTime.utc(2025, 12, 10));
    });

    test('seen ids accumulate and survive reloads', () async {
      await storage.saveSeenIds(<String>{'a', 'b'});
      expect(await storage.loadSeenIds(), <String>{'a', 'b'});
    });

    test('clearing the project cache keeps settings and flags', () async {
      await storage.savePlatforms(<String, bool>{'کارلنسر': false});
      await storage.toggleFavorite('keep-me', favorite: true);
      await storage.saveProjects(<FreelanceProject>[_project('gone')]);
      await storage.saveLastRefresh(DateTime.utc(2025, 12, 11));

      await storage.clearProjectCache();

      expect(await storage.loadProjects(), isEmpty);
      expect(await storage.loadLastRefresh(), isNull);
      expect((await storage.loadPlatforms())['کارلنسر'], isFalse);
      expect((await storage.loadProjectFlags())['keep-me']!.favorite, isTrue);
    });

    test('corrupted JSON never throws', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'radar_cached_projects': 'not json',
        'radar_project_state': '{broken',
        'radar_favorites': '[]',
      });
      final fresh = StorageService();
      expect(await fresh.loadProjects(), isEmpty);
      expect(await fresh.loadProjectFlags(), isEmpty);
      expect(await fresh.loadFavorites(), isEmpty);
    });
  });

  group('platform defaults', () {
    test('unknown keys are ignored and known ones are kept in order', () async {
      await storage.savePlatforms(<String, bool>{'کارلنسر': false, 'پونیشا': true});
      final platforms = await storage.loadPlatforms();
      expect(platforms.keys, containsAll(StorageService.defaultPlatforms));
      expect(platforms['کارلنسر'], isFalse);
      expect(platforms['پونیشا'], isTrue);
      expect(platforms['پارس‌کدرز'], isTrue);
    });

    test('a disabled-by-default source stays off even if an old payload enabled it', () async {
      // حامی‌ورکس is hijacked: a payload saved by an older build must never
      // bring its listing back.
      SharedPreferences.setMockInitialValues(<String, Object>{
        'radar_platforms': '{"حامی‌ورکس": true, "کارلنسر": false}',
      });
      final platforms = await StorageService().loadPlatforms();
      expect(platforms['حامی‌ورکس'], isFalse);
      expect(platforms['کارلنسر'], isFalse);
      expect(platforms['لنسریفای'], isTrue);
    });

    test('a new source appears after an update without losing user choices', () async {
      await storage.savePlatforms(<String, bool>{
        'کارلنسر': true,
        'پونیشا': false,
        'پارس‌کدرز': true,
      });
      final platforms = await storage.loadPlatforms();
      expect(platforms['پونیشا'], isFalse);
      expect(platforms['کافه پروژه'], isTrue);
    });
  });
}
