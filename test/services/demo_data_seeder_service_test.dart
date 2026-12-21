import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:team_sync/core/services/database_service.dart';
import 'package:team_sync/features/admin/services/demo_data_seeder_service.dart';
import 'package:team_sync/features/games/models/game.dart';
import 'package:team_sync/features/seasons/models/season.dart';
import 'package:team_sync/features/sports/services/basketball_strategy.dart';
import 'package:team_sync/features/sports/services/soccer_strategy.dart';
import 'package:team_sync/features/sports/services/sport_strategy.dart';
import 'package:team_sync/features/teams/models/team.dart';
import 'package:team_sync/features/teams/models/team_accomplishment.dart';

import '../helpers/firebase_mocks.dart';

class _MultiDbInMemoryProvider implements DatabaseProvider {
  final Map<String, Map<String, Map<String, Map<String, dynamic>>>> _dbs = {};
  final Map<String, String> _dbSports = {};
  String _currentDb = '';

  Map<String, Map<String, Map<String, dynamic>>> get _activeTables =>
      _dbs.putIfAbsent(_currentDb, () => {});

  Map<String, Map<String, dynamic>> _table(String name) =>
      _activeTables.putIfAbsent(name, () => {});

  List<Map<String, dynamic>> rows(String table) => _table(table)
      .entries
      .map((e) => {
            ...e.value,
            '_key': e.key,
          })
      .toList();

  @override
  String get path => _currentDb;

  @override
  Future<bool> get isImporting async => false;

  @override
  Future<bool> open(String path, {String? createWithSportId}) async {
    _currentDb = path;
    _dbs.putIfAbsent(path, () => {});
    if (createWithSportId != null) {
      _dbSports[path] = createWithSportId;
    }
    return true;
  }

  @override
  Future<bool> openFromPath(String path) async {
    _currentDb = path;
    return true;
  }

  @override
  Future<void> close() async {}

  @override
  Future<List<String>> getAvailableDatabases({String? sportFilter}) async {
    if (sportFilter == null) return _dbs.keys.toList();
    return _dbs.keys
        .where((dbName) => (_dbSports[dbName] ?? 'soccer') == sportFilter)
        .toList();
  }

  @override
  Future<List<Map<String, dynamic>>> query(
    String table, {
    String? path,
    String? where,
    List<dynamic>? whereArgs,
    String? orderBy,
    String? orderByChild,
    dynamic equalTo,
    dynamic startAt,
    dynamic endAt,
    int? limitToFirst,
    int? limitToLast,
  }) async {
    var list = rows(table);
    if (orderByChild != null && equalTo != null) {
      list = list.where((row) => row[orderByChild] == equalTo).toList();
    }
    if (limitToFirst != null && list.length > limitToFirst) {
      list = list.sublist(0, limitToFirst);
    }
    return list;
  }

  @override
  Future<String?> insert(
    String table,
    Map<String, dynamic> data, {
    String? key,
    String? path,
  }) async {
    final resolvedKey = key ?? data['id']?.toString() ?? 'auto_key';
    _table(table)[resolvedKey] = Map<String, dynamic>.from(data);
    return resolvedKey;
  }

  @override
  Future<void> update(
    String table,
    Map<String, dynamic> data, {
    String? path,
    String? key,
    String? where,
    List<dynamic>? whereArgs,
    String? orderByChild,
    dynamic equalTo,
  }) async {
    if (key != null) {
      final existing = _table(table)[key] ?? <String, dynamic>{};
      existing.addAll(data);
      _table(table)[key] = existing;
    }
  }

  @override
  Future<void> delete(
    String table, {
    String? path,
    String? key,
    String? where,
    List<dynamic>? whereArgs,
    String? orderByChild,
    dynamic equalTo,
  }) async {
    if (key != null) {
      _table(table).remove(key);
    } else if (orderByChild != null && equalTo != null) {
      _table(table).removeWhere((_, v) => v[orderByChild] == equalTo);
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    DatabaseService.isTest = true;
    SharedPreferences.setMockInitialValues({});
    await FirebaseMocks.setupFirebaseMocks(authenticatedUser: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (MethodCall methodCall) async => null,
    );
  });

  group('DemoDataSeederService', () {
    late _MultiDbInMemoryProvider provider;

    setUp(() {
      provider = _MultiDbInMemoryProvider();
      DatabaseService.instance.setProvider(provider);
      Team.clearCache();
    });

    test('recognizes demo review emails and ignores standard user emails', () {
      expect(
        DemoDataSeederService.isDemoEmail(
            DemoDataSeederService.defaultReviewEmail),
        isTrue,
      );
      expect(
          DemoDataSeederService.isDemoEmail('DEMO@teamsync.app'), isTrue);
      expect(
          DemoDataSeederService.isDemoEmail('applereview@icloud.com'), isTrue);
      expect(DemoDataSeederService.isDemoEmail('coach@school.edu'), isFalse);
      expect(DemoDataSeederService.isDemoEmail(null), isFalse);
    });

    test('seeds complete Soccer demo database with seasons, players, and games',
        () async {
      SportStrategy.initialize(SoccerStrategy());

      final dbName =
          await DemoDataSeederService.instance.seedDemoDatabaseForSport('soccer');
      expect(dbName, DemoDataSeederService.soccerDemoDbName);
      expect(provider.path, DemoDataSeederService.soccerDemoDbName);

      final team = await Team.fromId(1);
      expect(team.fullName, 'Metro United FC');

      final seasons = await Season.fromTeamId(1);
      expect(seasons.length, 2);

      final currentSeason = seasons.firstWhere((s) => s.id == 10);
      await currentSeason.load();

      expect(currentSeason.players.length, 11);
      expect(currentSeason.games.length, 7);

      // Verify both completed and live games exist for App Store reviewers
      expect(currentSeason.games.any((g) => g.isCompleted), isTrue);
      expect(
          currentSeason.games.any((g) => g.gameStatus == GameStatus.secondHalf),
          isTrue);

      final accomplishments = await TeamAccomplishment.listFromTeamId(1);
      expect(accomplishments.length, 2);

      final stats = await currentSeason.getStats();
      expect(stats, isNotNull);
      expect((stats!.teamStats['goals'] ?? 0) > 0, isTrue);
    });

    test(
        'seeds complete Basketball demo database with seasons, players, and games',
        () async {
      SportStrategy.initialize(BasketballStrategy());

      final dbName = await DemoDataSeederService.instance
          .seedDemoDatabaseForSport('basketball');
      expect(dbName, DemoDataSeederService.basketballDemoDbName);
      expect(provider.path, DemoDataSeederService.basketballDemoDbName);

      final team = await Team.fromId(1);
      expect(team.fullName, 'Metro Hoops Elite');

      final seasons = await Season.fromTeamId(1);
      expect(seasons.length, 2);

      final currentSeason = seasons.firstWhere((s) => s.id == 10);
      await currentSeason.load();

      expect(currentSeason.players.length, 8);
      expect(currentSeason.games.length, 7);
      expect(currentSeason.games.any((g) => g.isCompleted), isTrue);
      expect(
          currentSeason.games.any((g) => g.gameStatus == GameStatus.secondHalf),
          isTrue);

      final stats = await currentSeason.getStats();
      expect(stats, isNotNull);
      expect((stats!.teamStats['points'] ?? 0) > 0, isTrue);
    });

    test('seedBothSportsDemoDatabases seeds both sports and keeps active open',
        () async {
      SportStrategy.initialize(SoccerStrategy());

      final activeDb =
          await DemoDataSeederService.instance.seedBothSportsDemoDatabases();
      expect(activeDb, DemoDataSeederService.soccerDemoDbName);
      expect(
        await provider.getAvailableDatabases(sportFilter: 'soccer'),
        contains(DemoDataSeederService.soccerDemoDbName),
      );
      expect(
        await provider.getAvailableDatabases(sportFilter: 'basketball'),
        contains(DemoDataSeederService.basketballDemoDbName),
      );
    });
  });
}
