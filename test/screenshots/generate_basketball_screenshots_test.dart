import 'dart:io';
import 'dart:ui' as ui;

import 'package:eventify/eventify.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:responsive_framework/responsive_framework.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:team_sync/app_config.dart';
import 'package:team_sync/core/services/database_service.dart';
import 'package:team_sync/features/games/models/game.dart';
import 'package:team_sync/features/games/widgets/basketball_quick_event_bar.dart';
import 'package:team_sync/features/games/widgets/box_score_widget.dart';
import 'package:team_sync/features/games/widgets/game_view.dart';
import 'package:team_sync/features/games/widgets/scoreboard_widget.dart';
import 'package:team_sync/features/players/models/player.dart';
import 'package:team_sync/features/players/widgets/player_profile_page.dart';
import 'package:team_sync/features/seasons/models/season.dart';
import 'package:team_sync/features/seasons/widgets/record_holders_page.dart';
import 'package:team_sync/features/seasons/widgets/season_page.dart';
import 'package:team_sync/features/seasons/widgets/season_stats_page.dart';
import 'package:team_sync/features/sports/services/basketball_strategy.dart';
import 'package:team_sync/features/sports/services/sport_strategy.dart';
import 'package:team_sync/features/teams/models/team.dart';
import 'package:team_sync/features/teams/widgets/team_home_page.dart';
import 'package:team_sync/l10n/app_localizations.dart';

import '../helpers/firebase_mocks.dart';

const String _kFontFamily = 'AppSans';

class _ScreenshotDatabaseProvider implements DatabaseProvider {
  final Map<String, Map<String, Map<String, dynamic>>> _tables = {};
  String _path = 'demo_basketball';

  Map<String, Map<String, dynamic>> _table(String name) =>
      _tables.putIfAbsent(name, () => {});

  void seed(String table, String key, Map<String, dynamic> row) {
    _table(table)[key] = Map<String, dynamic>.from(row);
  }

  List<Map<String, dynamic>> rows(String table) =>
      _table(table).values.map((e) => Map<String, dynamic>.from(e)).toList();

  @override
  String get path => _path;

  @override
  Future<bool> get isImporting async => false;

  @override
  Future<bool> open(String path, {String? createWithSportId}) async {
    _path = path.isNotEmpty ? path : 'demo_basketball';
    return true;
  }

  @override
  Future<bool> openFromPath(String path) async {
    _path = path.isNotEmpty ? path : 'demo_basketball';
    return true;
  }

  @override
  Future<void> close() async {}

  @override
  Future<List<String>> getAvailableDatabases({String? sportFilter}) async =>
      ['demo_basketball'];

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
    if (limitToLast != null && list.length > limitToLast) {
      list = list.sublist(list.length - limitToLast);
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
    final resolvedKey =
        key ?? data['id']?.toString() ?? 'key_${_table(table).length + 1}';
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
    }
  }
}

Future<void> _loadRealFonts() async {
  // 1. Load MaterialIcons from Flutter SDK cache
  final materialFontCandidates = <String>[
    '/Users/toddtarbox/development/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  ];
  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  if (flutterRoot != null) {
    materialFontCandidates.insert(
      0,
      '$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
  }
  for (final path in materialFontCandidates) {
    final file = File(path);
    if (file.existsSync()) {
      final bytes = await file.readAsBytes();
      final loader = FontLoader('MaterialIcons')
        ..addFont(Future.value(ByteData.view(bytes.buffer)));
      await loader.load();
      break;
    }
  }

  // 2. Load system fonts (macOS SFNS/Arial or Linux DejaVu/Liberation)
  // so all font weights (w400, w500, w600, w700) and symbols render cleanly.
  final fontFiles = [
    '/System/Library/Fonts/SFNS.ttf',
    '/System/Library/Fonts/Supplemental/Arial.ttf',
    '/System/Library/Fonts/Supplemental/Arial Bold.ttf',
    '/System/Library/Fonts/Apple Symbols.ttf',
    '/System/Library/Fonts/Supplemental/ZapfDingbats.ttf',
    '/System/Library/Fonts/Supplemental/Arial Unicode.ttf',
    '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
    '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf',
    '/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf',
    '/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf',
  ];

  final loadedFontBytes = <ByteData>[];
  for (final p in fontFiles) {
    if (File(p).existsSync()) {
      final b = await File(p).readAsBytes();
      loadedFontBytes.add(ByteData.view(b.buffer));
    }
  }

  if (loadedFontBytes.isNotEmpty) {
    for (final family in [
      _kFontFamily,
      'Ahem',
      'Roboto',
      '.AppleSystemUIFont',
      '.SF UI Text',
      '.SF UI Display',
      'Helvetica',
      'monospace',
      'Courier',
    ]) {
      final loader = FontLoader(family);
      for (final data in loadedFontBytes) {
        loader.addFont(Future.value(data));
      }
      await loader.load();
    }
  }
}

class _DemoBasketballData {
  late final _ScreenshotDatabaseProvider db;
  late final Team myTeam;
  late final Team warriors;
  late final Team knights;
  late final Team eagles;
  late final Team titans;
  late final Season currentSeason;
  late final Season lastSeason;
  late final List<Player> players;
  late final Game featuredGame;

  Future<void> seedAll() async {
    Team.clearCache();
    db = _ScreenshotDatabaseProvider();
    DatabaseService.instance.setProvider(db);

    const orangeColor = Color(0xFFE65100);
    const navyColor = Color(0xFF1A237E);

    myTeam = const Team(
      id: 1,
      fullName: 'Metro Hoops Elite',
      shortName: 'Hoops Elite',
      color1: orangeColor,
      color2: navyColor,
      summary: '3x Regional Champions • Varsity Boys Basketball',
    );
    warriors = const Team(
      id: 2,
      fullName: 'Westside Warriors',
      shortName: 'Warriors',
      color1: Color(0xFF1565C0),
      color2: Colors.white,
    );
    knights = const Team(
      id: 3,
      fullName: 'Northview Knights',
      shortName: 'Knights',
      color1: Color(0xFF2E7D32),
      color2: Colors.white,
    );
    eagles = const Team(
      id: 4,
      fullName: 'Eastlake Eagles',
      shortName: 'Eagles',
      color1: Color(0xFF6A1B9A),
      color2: Colors.white,
    );
    titans = const Team(
      id: 5,
      fullName: 'Central Titans',
      shortName: 'Titans',
      color1: Color(0xFFC62828),
      color2: Colors.white,
    );

    for (final t in [myTeam, warriors, knights, eagles, titans]) {
      db.seed('Teams', '${t.id}', {
        'id': t.id,
        'fullName': t.fullName,
        'shortName': t.shortName,
        'color1': t.color1.toARGB32(),
        'color2': t.color2.toARGB32(),
        'summary': t.summary,
      });
    }

    db.seed('Seasons', '10', {
      'id': 10,
      'name': '2025-26 Varsity Season',
      'teamId': 1,
    });
    db.seed('Seasons', '9', {
      'id': 9,
      'name': '2024-25 Varsity Season',
      'teamId': 1,
    });

    final rosterSpecs = [
      (101, 'Marcus', 'Jordan', 23),
      (102, 'Jalen', 'Brooks', 11),
      (103, 'Damian', 'Cole', 34),
      (104, 'Devon', 'Mitchell', 5),
      (105, 'Tyler', 'Grant', 12),
      (106, 'Caleb', 'Vance', 21),
      (107, 'Xavier', 'Hayes', 3),
      (108, 'Lucas', 'Reed', 44),
    ];

    players = [];
    for (final spec in rosterSpecs) {
      final p = Player(
        id: spec.$1,
        teamId: 1,
        seasonId: 10,
        firstName: spec.$2,
        lastName: spec.$3,
        number: spec.$4,
      );
      players.add(p);
      db.seed('Players', '${p.id}', {
        'id': p.id,
        'teamId': 1,
        'seasonId': 10,
        'firstName': p.firstName,
        'lastName': p.lastName,
        'number': p.number,
      });
    }

    // Accomplishments & Awards
    db.seed('TeamAccomplishments', '1', {
      'id': 1,
      'teamId': 1,
      'title': '2026 Regional Champions',
      'description': 'Undefeated 14-0 Conference Record & Regional Title',
      'year': 2026,
      'displayOrder': 0,
    });
    db.seed('TeamAccomplishments', '2', {
      'id': 2,
      'teamId': 1,
      'title': 'Holiday Classic Tournament 1st Place',
      'description': 'Averaged 76.4 PPG across 4 tournament games',
      'year': 2025,
      'displayOrder': 1,
    });
    db.seed('TeamAwards', '1', {
      'id': 1,
      'teamId': 1,
      'seasonId': 10,
      'title': 'District 4A Champions',
      'description': '1st Place Regular Season & Tournament',
    });
    db.seed('PlayerAwards', '1', {
      'id': 1,
      'playerId': 101,
      'seasonId': 10,
      'title': 'First-Team All-State MVP',
      'description': '24.8 PPG • 6.4 RPG • 5.8 APG • 42% 3PT',
    });
    db.seed('PlayerAwards', '2', {
      'id': 2,
      'playerId': 101,
      'seasonId': 10,
      'title': 'Regional Finals Player of the Game',
      'description': '32 PTS (6 3PM), 8 AST, 4 STL vs. Westside Warriors',
    });

    // Seed 5 Completed Games in Season 10 + 2 in Season 9
    final gameSpecs = [
      (501, 10, myTeam, warriors, 78, 71, DateTime(2026, 2, 20), GameStatus.gameFinal, 'Regional Finals'),
      (502, 10, knights, myTeam, 62, 74, DateTime(2026, 2, 14), GameStatus.gameFinal, 'Regional Semifinal'),
      (503, 10, myTeam, eagles, 82, 65, DateTime(2026, 2, 7), GameStatus.gameFinal, 'Conference Game'),
      (504, 10, titans, myTeam, 68, 79, DateTime(2026, 1, 31), GameStatus.gameFinal, 'Conference Game'),
      (505, 10, myTeam, warriors, 71, 73, DateTime(2026, 1, 24), GameStatus.gameFinalOT, 'Overtime Thriller'),
      (401, 9, myTeam, knights, 69, 58, DateTime(2025, 2, 15), GameStatus.gameFinal, '2025 Playoffs'),
    ];

    int eventId = 1000;
    void addEvent({
      required int gameId,
      required int seasonId,
      required int teamId,
      int? playerId,
      required String type,
      required int data,
      required int period,
      required int minute,
    }) {
      eventId++;
      db.seed('Events', '$eventId', {
        'id': eventId,
        'index': eventId,
        'gameId': gameId,
        'seasonId': seasonId,
        'teamId': teamId,
        'playerId': playerId ?? -1,
        'eventType': type,
        'eventData': data,
        'eventPeriod': period,
        'eventMinute': minute,
        'eventUrls': '',
      });
    }

    for (final g in gameSpecs) {
      db.seed('Games', '${g.$1}', {
        'id': g.$1,
        'seasonId': g.$2,
        'homeTeamId': g.$3.id,
        'awayTeamId': g.$4.id,
        'homeTeamScore': g.$5,
        'awayTeamScore': g.$6,
        'date': g.$7.toIso8601String(),
        'gameStatus': g.$8.index,
        'description': g.$9,
        'gameLinks': '',
        'isScrimmage': 0,
      });
    }

    // Seed rich quarter-by-quarter events for Game 501 (78 - 71 vs Westside Warriors)
    // Periods in Basketball BoxScoreWidget: 1=Q1, 3=Q2, 5=Q3, 7=Q4
    final qScores = [
      // (period, my3PT, my2PT, myFT, opp3PT, opp2PT, oppFT)
      (1, 3, 5, 1, 2, 5, 2), // Q1: 20 - 18
      (3, 2, 6, 3, 3, 3, 2), // Q2: 21 - 17
      (5, 3, 4, 1, 2, 5, 3), // Q3: 18 - 19
      (7, 2, 5, 3, 1, 6, 2), // Q4: 19 - 17 => Total 78 - 71
    ];

    int minuteCounter = 1;
    for (final q in qScores) {
      final period = q.$1;
      for (int i = 0; i < q.$2; i++) {
        final shooter = players[i % 4];
        final assister = players[(i + 1) % 5];
        addEvent(
          gameId: 501,
          seasonId: 10,
          teamId: 1,
          playerId: shooter.id,
          type: 'Point',
          data: 3,
          period: period,
          minute: minuteCounter++,
        );
        addEvent(
          gameId: 501,
          seasonId: 10,
          teamId: 1,
          playerId: assister.id,
          type: 'Assist',
          data: eventId,
          period: period,
          minute: minuteCounter,
        );
      }
      for (int i = 0; i < q.$3; i++) {
        final shooter = players[(i + 1) % 6];
        addEvent(
          gameId: 501,
          seasonId: 10,
          teamId: 1,
          playerId: shooter.id,
          type: 'Point',
          data: 2,
          period: period,
          minute: minuteCounter++,
        );
      }
      for (int i = 0; i < q.$4; i++) {
        final shooter = players[i % 3];
        addEvent(
          gameId: 501,
          seasonId: 10,
          teamId: 1,
          playerId: shooter.id,
          type: 'Point',
          data: 1,
          period: period,
          minute: minuteCounter++,
        );
      }
      // Opponent points
      for (int i = 0; i < q.$5; i++) {
        addEvent(
          gameId: 501,
          seasonId: 10,
          teamId: 2,
          type: 'Point',
          data: 3,
          period: period,
          minute: minuteCounter++,
        );
      }
      for (int i = 0; i < q.$6; i++) {
        addEvent(
          gameId: 501,
          seasonId: 10,
          teamId: 2,
          type: 'Point',
          data: 2,
          period: period,
          minute: minuteCounter++,
        );
      }
      for (int i = 0; i < q.$7; i++) {
        addEvent(
          gameId: 501,
          seasonId: 10,
          teamId: 2,
          type: 'Point',
          data: 1,
          period: period,
          minute: minuteCounter++,
        );
      }

      // Rebounds, Steals, Blocks, Misses for realistic FG% / 3P% / FT%
      for (int m = 0; m < 4; m++) {
        addEvent(
            gameId: 501,
            seasonId: 10,
            teamId: 1,
            playerId: players[m % 4].id,
            type: 'Miss',
            data: 3,
            period: period,
            minute: minuteCounter++);
        addEvent(
            gameId: 501,
            seasonId: 10,
            teamId: 1,
            playerId: players[(m + 1) % 6].id,
            type: 'Miss',
            data: 2,
            period: period,
            minute: minuteCounter++);
      }
      addEvent(
          gameId: 501,
          seasonId: 10,
          teamId: 1,
          playerId: players[0].id,
          type: 'Miss',
          data: 1,
          period: period,
          minute: minuteCounter++);
      addEvent(
          gameId: 501,
          seasonId: 10,
          teamId: 1,
          playerId: players[2].id,
          type: 'Rebound',
          data: 3,
          period: period,
          minute: minuteCounter++);
      addEvent(
          gameId: 501,
          seasonId: 10,
          teamId: 1,
          playerId: players[5].id,
          type: 'Rebound',
          data: 2,
          period: period,
          minute: minuteCounter++);
      addEvent(
          gameId: 501,
          seasonId: 10,
          teamId: 1,
          playerId: players[0].id,
          type: 'Steal',
          data: 0,
          period: period,
          minute: minuteCounter++);
      addEvent(
          gameId: 501,
          seasonId: 10,
          teamId: 1,
          playerId: players[2].id,
          type: 'Block',
          data: 0,
          period: period,
          minute: minuteCounter++);
      for (int m = 0; m < 3; m++) {
        addEvent(
            gameId: 501,
            seasonId: 10,
            teamId: 2,
            type: 'Miss',
            data: 3,
            period: period,
            minute: minuteCounter++);
        addEvent(
            gameId: 501,
            seasonId: 10,
            teamId: 2,
            type: 'Miss',
            data: 2,
            period: period,
            minute: minuteCounter++);
      }
      addEvent(
          gameId: 501,
          seasonId: 10,
          teamId: 2,
          type: 'Rebound',
          data: 3,
          period: period,
          minute: minuteCounter++);
    }

    // Seed additional events across games 502, 503, 504, 401 so season/career leaderboards are stacked
    for (final gId in [502, 503, 504]) {
      for (int idx = 0; idx < players.length; idx++) {
        final p = players[idx];
        final threeCount = (idx == 0) ? 4 : (idx < 3 ? 2 : 1);
        final twoCount = (idx < 4) ? 5 : 2;
        for (int c = 0; c < threeCount; c++) {
          addEvent(
              gameId: gId,
              seasonId: 10,
              teamId: 1,
              playerId: p.id,
              type: 'Point',
              data: 3,
              period: 1 + (c % 4) * 2,
              minute: 5 + c);
          addEvent(
              gameId: gId,
              seasonId: 10,
              teamId: 1,
              playerId: p.id,
              type: 'Miss',
              data: 3,
              period: 1 + (c % 4) * 2,
              minute: 6 + c);
        }
        for (int c = 0; c < twoCount; c++) {
          addEvent(
              gameId: gId,
              seasonId: 10,
              teamId: 1,
              playerId: p.id,
              type: 'Point',
              data: 2,
              period: 1 + (c % 4) * 2,
              minute: 10 + c);
          if (c.isEven) {
            addEvent(
                gameId: gId,
                seasonId: 10,
                teamId: 1,
                playerId: p.id,
                type: 'Miss',
                data: 2,
                period: 1 + (c % 4) * 2,
                minute: 11 + c);
          }
        }
        addEvent(
            gameId: gId,
            seasonId: 10,
            teamId: 1,
            playerId: p.id,
            type: 'Point',
            data: 1,
            period: 7,
            minute: 28);
        addEvent(
            gameId: gId,
            seasonId: 10,
            teamId: 1,
            playerId: p.id,
            type: 'Rebound',
            data: idx.isEven ? 3 : 2,
            period: 3,
            minute: 14);
        addEvent(
            gameId: gId,
            seasonId: 10,
            teamId: 1,
            playerId: p.id,
            type: 'Assist',
            data: 0,
            period: 5,
            minute: 19);
        if (idx < 4) {
          addEvent(
              gameId: gId,
              seasonId: 10,
              teamId: 1,
              playerId: p.id,
              type: 'Steal',
              data: 0,
              period: 5,
              minute: 21);
          addEvent(
              gameId: gId,
              seasonId: 10,
              teamId: 1,
              playerId: p.id,
              type: 'Block',
              data: 0,
              period: 7,
              minute: 24);
        }
      }
      // Opponent stats for comparison bars
      for (int c = 0; c < 6; c++) {
        addEvent(
            gameId: gId,
            seasonId: 10,
            teamId: 3,
            type: 'Point',
            data: 3,
            period: 1,
            minute: 4 + c);
        addEvent(
            gameId: gId,
            seasonId: 10,
            teamId: 3,
            type: 'Point',
            data: 2,
            period: 3,
            minute: 12 + c);
        addEvent(
            gameId: gId,
            seasonId: 10,
            teamId: 3,
            type: 'Rebound',
            data: 3,
            period: 5,
            minute: 18 + c);
      }
    }

    currentSeason = Season(
      id: 10,
      name: '2025-26 Varsity Season',
      teamId: 1,
    );
    await currentSeason.load();

    lastSeason = Season(
      id: 9,
      name: '2024-25 Varsity Season',
      teamId: 1,
    );
    await lastSeason.load();

    featuredGame = currentSeason.games.firstWhere((g) => g.id == 501);
    await featuredGame.loadGameEvents();
  }
}

Widget _buildStatusBarOverlay(Widget child, {required bool isTablet}) {
  final topPad = isTablet ? 28.0 : 44.0;
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Stack(
      children: [
        MediaQuery.fromView(
          view: WidgetsBinding.instance.platformDispatcher.views.first,
          child: Builder(
            builder: (context) {
              final mq = MediaQuery.of(context);
              return MediaQuery(
                data: mq.copyWith(
                  padding: EdgeInsets.only(top: topPad, bottom: 16),
                  viewPadding: EdgeInsets.only(top: topPad, bottom: 16),
                ),
                child: child,
              );
            },
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: topPad,
          child: IgnorePointer(
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: isTablet ? 24 : 22,
                vertical: isTablet ? 4 : 10,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    '9:41',
                    style: TextStyle(
                      fontFamily: _kFontFamily,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF1C1B1F),
                      decoration: TextDecoration.none,
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: const [
                      Icon(Icons.signal_cellular_alt,
                          size: 16, color: Color(0xFF1C1B1F)),
                      SizedBox(width: 5),
                      Icon(Icons.wifi, size: 16, color: Color(0xFF1C1B1F)),
                      SizedBox(width: 5),
                      Icon(Icons.battery_full,
                          size: 18, color: Color(0xFF1C1B1F)),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

Widget _wrapBasketballApp(
  GlobalKey boundaryKey,
  Widget page, {
  required bool isTablet,
}) {
  final baseTheme = ThemeData(
    fontFamily: _kFontFamily,
    colorScheme: ColorScheme.fromSeed(
      seedColor: SportStrategy.current.primaryColor,
    ),
    useMaterial3: true,
    appBarTheme: AppBarTheme(
      iconTheme: IconThemeData(color: SportStrategy.current.primaryColor),
      actionsIconTheme:
          IconThemeData(color: SportStrategy.current.primaryColor),
      titleTextStyle: TextStyle(
        fontFamily: _kFontFamily,
        color: SportStrategy.current.primaryColor,
        fontSize: 20,
        fontWeight: FontWeight.w600,
      ),
    ),
  );

  return RepaintBoundary(
    key: boundaryKey,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      title: SportStrategy.current.appTitle,
      theme: baseTheme,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => ResponsiveBreakpoints.builder(
        child: _buildStatusBarOverlay(child!, isTablet: isTablet),
        breakpoints: const [
          Breakpoint(start: 0, end: 450, name: MOBILE),
          Breakpoint(start: 451, end: 800, name: TABLET),
          Breakpoint(start: 801, end: 1920, name: DESKTOP),
        ],
      ),
      home: page,
    ),
  );
}

Widget _buildLiveBasketballGameScreen(_DemoBasketballData data) {
  final emitter = EventEmitter();
  final baseGame = data.featuredGame;
  final season = data.currentSeason;

  // Present game in active 4th Quarter so the 13-button BasketballQuickEventBar is expanded
  final liveGame = Game(
    id: baseGame.id,
    seasonId: baseGame.seasonId,
    homeTeam: baseGame.homeTeam,
    awayTeam: baseGame.awayTeam,
    homeTeamScore: baseGame.homeTeamScore,
    awayTeamScore: baseGame.awayTeamScore,
    date: baseGame.date,
    gameStatus: GameStatus.secondHalfOvertime, // 4th Quarter active in Basketball
    description: baseGame.description,
    gameLinks: baseGame.gameLinks,
  )
    ..allGameEvents = baseGame.allGameEvents
    ..scoringEvents = baseGame.scoringEvents
    ..gameEvents = baseGame.gameEvents;

  return Scaffold(
    appBar: AppBar(
      leading: const Icon(Icons.arrow_back),
      title: Text(
        '${liveGame.homeTeam.shortName} vs ${liveGame.awayTeam.shortName}',
        style: const TextStyle(
          fontFamily: _kFontFamily,
          fontWeight: FontWeight.bold,
        ),
      ),
      actions: const [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 8),
          child: Icon(Icons.analytics),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 8),
          child: Icon(Icons.share),
        ),
      ],
    ),
    body: Column(
      children: [
        ScoreboardWidget(
          season: season,
          game: liveGame,
          teamId: data.myTeam.id,
          compact: true,
        ),
        BoxScoreWidget(
          game: liveGame,
          season: season,
        ),
        BasketballQuickEventBar(
          game: liveGame,
          season: season,
          onQuickEvent: (_) {},
        ),
        Expanded(
          child: GameView(
            season: season,
            game: liveGame,
            eventEmitter: emitter,
          ),
        ),
      ],
    ),
  );
}

Future<void> _pumpFrames(WidgetTester tester, [int count = 15]) async {
  for (int i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _saveBoundaryPng(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String outPath,
  double pixelRatio,
) async {
  final boundary =
      boundaryKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
  late ui.Image image;
  await tester.runAsync(() async {
    image = await boundary.toImage(pixelRatio: pixelRatio);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    final bytes = byteData!.buffer.asUint8List();
    final file = File(outPath);
    file.parent.createSync(recursive: true);
    await file.writeAsBytes(bytes);
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    DatabaseService.isTest = true;
    AppConfig.initialize(AppConfig.basketball);
    SportStrategy.initialize(BasketballStrategy());

    SharedPreferences.setMockInitialValues({
      'isFirstLaunch': false,
      'hasSeenNoDatabasePrompt': true,
      'team_recent_games_expanded': true,
      'team_analytics_expanded': true,
      'team_accomplishments_expanded': true,
      'awards_expanded': false,
    });

    await FirebaseMocks.setupFirebaseMocks(authenticatedUser: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (MethodCall methodCall) async => null,
    );

    await _loadRealFonts();
  });

  testWidgets('Generate raw phone & tablet screenshots for TeamSync Basketball',
      (WidgetTester tester) async {
    final demo = _DemoBasketballData();
    await tester.runAsync(() async {
      await demo.seedAll();
    });

    // Target specifications:
    // Phone:     logical 430 x 932   @ 3.0x => 1290 x 2796 (iPhone 6.7"/6.5" App Store native)
    // Tablet:    logical 1024 x 1366 @ 2.0x => 2048 x 2732 (iPad Pro 12.9"/13" App Store native)
    // Duo Outer: logical 466 x 678   @ 3.0x => 1398 x 2034 (iPhone Duo Outer/Folded Display native)
    // Duo Inner: logical 669 x 951   @ 3.0x => 2007 x 2853 (iPhone Duo Inner/Unfolded Display native)
    final targets = [
      (
        folder: 'phone',
        logicalSize: const Size(430, 932),
        pixelRatio: 3.0,
        isTablet: false,
      ),
      (
        folder: 'tablet',
        logicalSize: const Size(1024, 1366),
        pixelRatio: 2.0,
        isTablet: true,
      ),
      (
        folder: 'duo_outer',
        logicalSize: const Size(466, 678),
        pixelRatio: 3.0,
        isTablet: false,
      ),
      (
        folder: 'duo_inner',
        logicalSize: const Size(669, 951),
        pixelRatio: 3.0,
        isTablet: true,
      ),
    ];

    for (final target in targets) {
      await tester.binding.setSurfaceSize(target.logicalSize);
      tester.view.physicalSize = target.logicalSize * target.pixelRatio;
      tester.view.devicePixelRatio = target.pixelRatio;

      final screens = <(String, Widget Function())>[
        (
          '01_team_home',
          () => const TeamHomePage(databaseId: 'demo_basketball'),
        ),
        (
          '02_live_game_box_score',
          () => _buildLiveBasketballGameScreen(demo),
        ),
        (
          '03_season_stats',
          () => SeasonStatsPage(season: demo.currentSeason),
        ),
        (
          '04_record_holders',
          () => RecordHoldersPage(team: demo.myTeam),
        ),
        (
          '05_season_schedule',
          () => SeasonPage(season: demo.currentSeason),
        ),
        (
          '06_player_profile',
          () => PlayerProfilePage(
                player: demo.players.first,
                currentSeason: demo.currentSeason,
              ),
        ),
      ];

      for (final screen in screens) {
        final key = GlobalKey();
        await tester.pumpWidget(
          _wrapBasketballApp(
            key,
            screen.$2(),
            isTablet: target.isTablet,
          ),
        );
        await _pumpFrames(tester, 20);

        final outPath =
            'screenshots/basketball/raw/${target.folder}/${screen.$1}.png';
        await _saveBoundaryPng(tester, key, outPath, target.pixelRatio);
        stdout.writeln('Captured: $outPath');
      }
    }

    await tester.binding.setSurfaceSize(null);
    tester.view.reset();
  });
}
