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
import 'package:team_sync/features/game_events/models/game_event.dart';
import 'package:team_sync/features/games/models/game.dart';
import 'package:team_sync/features/games/widgets/box_score_widget.dart';
import 'package:team_sync/features/games/widgets/game_view.dart';
import 'package:team_sync/features/games/widgets/scoreboard_widget.dart';
import 'package:team_sync/features/games/widgets/soccer_quick_event_bar.dart';
import 'package:team_sync/features/players/models/player.dart';
import 'package:team_sync/features/players/widgets/player_profile_page.dart';
import 'package:team_sync/features/seasons/models/season.dart';
import 'package:team_sync/features/seasons/widgets/record_holders_page.dart';
import 'package:team_sync/features/seasons/widgets/season_page.dart';
import 'package:team_sync/features/seasons/widgets/season_stats_page.dart';
import 'package:team_sync/features/sports/services/soccer_strategy.dart';
import 'package:team_sync/features/sports/services/sport_strategy.dart';
import 'package:team_sync/features/teams/models/team.dart';
import 'package:team_sync/features/teams/widgets/team_home_page.dart';
import 'package:team_sync/l10n/app_localizations.dart';

import '../helpers/firebase_mocks.dart';

const String _kFontFamily = 'AppSans';

class _ScreenshotDatabaseProvider implements DatabaseProvider {
  final Map<String, Map<String, Map<String, dynamic>>> _tables = {};
  String _path = 'demo_soccer';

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
    _path = path.isNotEmpty ? path : 'demo_soccer';
    return true;
  }

  @override
  Future<bool> openFromPath(String path) async {
    _path = path.isNotEmpty ? path : 'demo_soccer';
    return true;
  }

  @override
  Future<void> close() async {}

  @override
  Future<List<String>> getAvailableDatabases({String? sportFilter}) async =>
      ['demo_soccer'];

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

class _DemoSoccerData {
  late final _ScreenshotDatabaseProvider db;
  late final Team myTeam;
  late final Team united;
  late final Team rovers;
  late final Team athletic;
  late final Team dynamo;
  late final Season currentSeason;
  late final Season lastSeason;
  late final List<Player> players;
  late final Game featuredGame;

  Future<void> seedAll() async {
    Team.clearCache();
    db = _ScreenshotDatabaseProvider();
    DatabaseService.instance.setProvider(db);

    const emeraldColor = Color(0xFF1B5E20);
    const goldNavyColor = Color(0xFF0D47A1);

    myTeam = const Team(
      id: 1,
      fullName: 'Metro City FC',
      shortName: 'Metro FC',
      color1: emeraldColor,
      color2: goldNavyColor,
      summary: '3x State Cup Champions • Premier Varsity Soccer',
    );
    united = const Team(
      id: 2,
      fullName: 'Westside United',
      shortName: 'United',
      color1: Color(0xFF1565C0),
      color2: Colors.white,
    );
    rovers = const Team(
      id: 3,
      fullName: 'Northview Rovers',
      shortName: 'Rovers',
      color1: Color(0xFFC62828),
      color2: Colors.white,
    );
    athletic = const Team(
      id: 4,
      fullName: 'Eastlake Athletic',
      shortName: 'Athletic',
      color1: Color(0xFF6A1B9A),
      color2: Colors.white,
    );
    dynamo = const Team(
      id: 5,
      fullName: 'Central Dynamo',
      shortName: 'Dynamo',
      color1: Color(0xFFEF6C00),
      color2: Colors.white,
    );

    for (final t in [myTeam, united, rovers, athletic, dynamo]) {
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
      'name': '2025-26 Premier Season',
      'teamId': 1,
    });
    db.seed('Seasons', '9', {
      'id': 9,
      'name': '2024-25 Premier Season',
      'teamId': 1,
    });

    final rosterSpecs = [
      (101, 'Mateo', 'Silva', 10),
      (102, 'Liam', 'Carter', 9),
      (103, 'Noah', 'Vance', 7),
      (104, 'Ethan', 'Brooks', 8),
      (105, 'Lucas', 'Reyes', 11),
      (106, 'Julian', 'Keller', 4),
      (107, 'Mason', 'Hayes', 6),
      (108, 'Oliver', 'Grant', 1),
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
      'title': '2026 State Cup Champions',
      'description': 'Undefeated 15-0-1 Record • +34 Goal Differential',
      'year': 2026,
      'displayOrder': 0,
    });
    db.seed('TeamAccomplishments', '2', {
      'id': 2,
      'teamId': 1,
      'title': 'Premier Showcase Invitational Winners',
      'description': '4 Clean Sheets & 14 Goals Scored in 4 Matches',
      'year': 2025,
      'displayOrder': 1,
    });
    db.seed('TeamAwards', '1', {
      'id': 1,
      'teamId': 1,
      'seasonId': 10,
      'title': 'Region 1A Premier Shield',
      'description': '1st Place League Table & State Cup Title',
    });
    db.seed('PlayerAwards', '1', {
      'id': 1,
      'playerId': 101,
      'seasonId': 10,
      'title': 'Golden Boot & All-State Player of the Year',
      'description': '18 Goals • 11 Assists • 68% Shots on Target',
    });
    db.seed('PlayerAwards', '2', {
      'id': 2,
      'playerId': 101,
      'seasonId': 10,
      'title': 'State Cup Final Man of the Match',
      'description': '2 Goals, 1 Assist & Game-Winner vs. Westside United',
    });

    final gameSpecs = [
      (501, 10, myTeam, united, 3, 1, DateTime(2026, 5, 18), GameStatus.gameFinal, 'State Cup Final'),
      (502, 10, rovers, myTeam, 1, 4, DateTime(2026, 5, 11), GameStatus.gameFinal, 'State Cup Semifinal'),
      (503, 10, myTeam, athletic, 2, 0, DateTime(2026, 5, 4), GameStatus.gameFinal, 'Premier League Match'),
      (504, 10, dynamo, myTeam, 1, 3, DateTime(2026, 4, 27), GameStatus.gameFinal, 'Premier League Match'),
      (505, 10, myTeam, united, 2, 2, DateTime(2026, 4, 19), GameStatus.gameFinalOT, 'Derby Draw (AET)'),
      (401, 9, myTeam, rovers, 3, 0, DateTime(2025, 5, 15), GameStatus.gameFinal, '2025 State Playoffs'),
    ];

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

    int eventId = 1000;
    int addEvent({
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
      return eventId;
    }

    // Seed rich events for Match 501 (3 - 1 vs Westside United)
    // ShotResult: 0=goal, 1=onTargetSave, 2=offTargetPost, 3=offTarget, 4=onTargetBlock
    // 1st Half (period 1)
    addEvent(
      gameId: 501,
      seasonId: 10,
      teamId: 1,
      playerId: players[0].id, // Mateo Silva
      type: 'Shot',
      data: ShotResult.goal.index,
      period: 1,
      minute: 14,
    );
    addEvent(
      gameId: 501,
      seasonId: 10,
      teamId: 1,
      playerId: players[2].id, // Noah Vance
      type: 'Assist',
      data: 0,
      period: 1,
      minute: 14,
    );
    addEvent(
      gameId: 501,
      seasonId: 10,
      teamId: 2,
      type: 'Shot',
      data: ShotResult.goal.index,
      period: 1,
      minute: 28,
    );
    addEvent(
      gameId: 501,
      seasonId: 10,
      teamId: 1,
      playerId: players[1].id, // Liam Carter
      type: 'Shot',
      data: ShotResult.goal.index,
      period: 1,
      minute: 39,
    );
    addEvent(
      gameId: 501,
      seasonId: 10,
      teamId: 1,
      playerId: players[0].id, // Mateo Silva
      type: 'Assist',
      data: 0,
      period: 1,
      minute: 39,
    );

    // 2nd Half (period 3)
    addEvent(
      gameId: 501,
      seasonId: 10,
      teamId: 1,
      playerId: players[0].id, // Mateo Silva
      type: 'Shot',
      data: ShotResult.goal.index,
      period: 3,
      minute: 72,
    );
    addEvent(
      gameId: 501,
      seasonId: 10,
      teamId: 1,
      playerId: players[3].id, // Ethan Brooks
      type: 'Assist',
      data: 0,
      period: 3,
      minute: 72,
    );

    // Additional shots, saves, corners, fouls, cards in Match 501
    for (int i = 0; i < 6; i++) {
      addEvent(
        gameId: 501,
        seasonId: 10,
        teamId: 1,
        playerId: players[i % 5].id,
        type: 'Shot',
        data: i.isEven ? ShotResult.onTargetSave.index : ShotResult.offTarget.index,
        period: i < 3 ? 1 : 3,
        minute: 18 + i * 9,
      );
      addEvent(
        gameId: 501,
        seasonId: 10,
        teamId: 1,
        playerId: players[i % 4].id,
        type: 'Corner',
        data: 0,
        period: i < 3 ? 1 : 3,
        minute: 20 + i * 8,
      );
    }
    for (int i = 0; i < 4; i++) {
      addEvent(
        gameId: 501,
        seasonId: 10,
        teamId: 2,
        type: 'Shot',
        data: ShotResult.onTargetSave.index,
        period: i < 2 ? 1 : 3,
        minute: 22 + i * 14,
      );
      addEvent(
        gameId: 501,
        seasonId: 10,
        teamId: 1,
        playerId: players[7].id, // Oliver Grant (GK)
        type: 'Save',
        data: 0,
        period: i < 2 ? 1 : 3,
        minute: 22 + i * 14,
      );
      addEvent(
        gameId: 501,
        seasonId: 10,
        teamId: 2,
        type: 'Corner',
        data: 0,
        period: i < 2 ? 1 : 3,
        minute: 25 + i * 12,
      );
    }
    addEvent(
      gameId: 501,
      seasonId: 10,
      teamId: 1,
      playerId: players[5].id,
      type: 'Card',
      data: 0, // Yellow card
      period: 3,
      minute: 64,
    );

    // Seed rich season stats across matches 502, 503, 504, 401
    for (final gId in [502, 503, 504]) {
      for (int idx = 0; idx < players.length; idx++) {
        final p = players[idx];
        final goalsCount = (idx == 0) ? 3 : (idx < 3 ? 2 : (idx < 5 ? 1 : 0));
        for (int g = 0; g < goalsCount; g++) {
          addEvent(
            gameId: gId,
            seasonId: 10,
            teamId: 1,
            playerId: p.id,
            type: 'Shot',
            data: ShotResult.goal.index,
            period: g.isEven ? 1 : 3,
            minute: 12 + g * 23 + idx,
          );
        }
        for (int s = 0; s < (idx < 5 ? 3 : 1); s++) {
          addEvent(
            gameId: gId,
            seasonId: 10,
            teamId: 1,
            playerId: p.id,
            type: 'Shot',
            data: s.isEven ? ShotResult.onTargetSave.index : ShotResult.offTargetPost.index,
            period: s.isEven ? 1 : 3,
            minute: 15 + s * 19,
          );
        }
        if (idx < 5) {
          addEvent(
            gameId: gId,
            seasonId: 10,
            teamId: 1,
            playerId: p.id,
            type: 'Assist',
            data: 0,
            period: 1,
            minute: 30 + idx,
          );
          addEvent(
            gameId: gId,
            seasonId: 10,
            teamId: 1,
            playerId: p.id,
            type: 'Corner',
            data: 0,
            period: 3,
            minute: 52 + idx,
          );
        }
        if (idx == 7) {
          for (int sv = 0; sv < 4; sv++) {
            addEvent(
              gameId: gId,
              seasonId: 10,
              teamId: 1,
              playerId: p.id,
              type: 'Save',
              data: 0,
              period: sv.isEven ? 1 : 3,
              minute: 18 + sv * 16,
            );
          }
        }
      }
      // Opponent stats for comparison bars
      for (int c = 0; c < 4; c++) {
        addEvent(
          gameId: gId,
          seasonId: 10,
          teamId: 3,
          type: 'Shot',
          data: c == 0 ? ShotResult.goal.index : ShotResult.onTargetSave.index,
          period: c.isEven ? 1 : 3,
          minute: 20 + c * 15,
        );
        addEvent(
          gameId: gId,
          seasonId: 10,
          teamId: 3,
          type: 'Corner',
          data: 0,
          period: 3,
          minute: 48 + c * 7,
        );
      }
    }

    currentSeason = Season(
      id: 10,
      name: '2025-26 Premier Season',
      teamId: 1,
    );
    await currentSeason.load();

    lastSeason = Season(
      id: 9,
      name: '2024-25 Premier Season',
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

Widget _wrapSoccerApp(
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

Widget _buildLiveSoccerMatchScreen(_DemoSoccerData data) {
  final emitter = EventEmitter();
  final baseGame = data.featuredGame;
  final season = data.currentSeason;

  final liveGame = Game(
    id: baseGame.id,
    seasonId: baseGame.seasonId,
    homeTeam: baseGame.homeTeam,
    awayTeam: baseGame.awayTeam,
    homeTeamScore: baseGame.homeTeamScore,
    awayTeamScore: baseGame.awayTeamScore,
    date: baseGame.date,
    gameStatus: GameStatus.secondHalf,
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
        SoccerQuickEventBar(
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
    AppConfig.initialize(AppConfig.soccer);
    SportStrategy.initialize(SoccerStrategy());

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

  testWidgets('Generate raw phone, tablet & iPhone Duo screenshots for TeamSync Soccer',
      (WidgetTester tester) async {
    final demo = _DemoSoccerData();
    await tester.runAsync(() async {
      await demo.seedAll();
    });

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
          () => const TeamHomePage(databaseId: 'demo_soccer'),
        ),
        (
          '02_live_match_tracker',
          () => _buildLiveSoccerMatchScreen(demo),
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
          _wrapSoccerApp(
            key,
            screen.$2(),
            isTablet: target.isTablet,
          ),
        );
        await _pumpFrames(tester, 20);

        final outPath =
            'screenshots/soccer/raw/${target.folder}/${screen.$1}.png';
        await _saveBoundaryPng(tester, key, outPath, target.pixelRatio);
        stdout.writeln('Captured: $outPath');
      }
    }

    await tester.binding.setSurfaceSize(null);
    tester.view.reset();
  });
}
