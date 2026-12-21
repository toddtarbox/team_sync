import 'package:eventify/eventify.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:responsive_framework/responsive_framework.dart';
import 'package:team_sync/core/services/database_service.dart';
import 'package:team_sync/features/game_events/models/game_event.dart';
import 'package:team_sync/features/games/models/game.dart';
import 'package:team_sync/features/games/widgets/basketball_quick_event_bar.dart';
import 'package:team_sync/features/games/widgets/box_score_widget.dart';
import 'package:team_sync/features/games/widgets/game_view.dart';
import 'package:team_sync/features/players/models/player.dart';
import 'package:team_sync/features/seasons/models/season.dart';
import 'package:team_sync/features/sports/services/basketball_strategy.dart';
import 'package:team_sync/features/sports/services/soccer_strategy.dart';
import 'package:team_sync/features/sports/services/sport_strategy.dart';
import 'package:team_sync/features/teams/models/team.dart';
import 'package:team_sync/l10n/app_localizations.dart';

import '../helpers/firebase_mocks.dart';

class _InMemoryDatabaseProvider implements DatabaseProvider {
  final Map<String, Map<String, Map<String, dynamic>>> _tables = {};

  Map<String, Map<String, dynamic>> _table(String name) =>
      _tables.putIfAbsent(name, () => {});

  void seed(String table, String key, Map<String, dynamic> row) {
    _table(table)[key] = Map<String, dynamic>.from(row);
  }

  List<Map<String, dynamic>> rows(String table) =>
      _table(table).values.map((e) => Map<String, dynamic>.from(e)).toList();

  @override
  String get path => 'in_memory_test';

  @override
  Future<bool> get isImporting async => false;

  @override
  Future<bool> open(String path, {String? createWithSportId}) async => true;

  @override
  Future<bool> openFromPath(String path) async => true;

  @override
  Future<void> close() async {}

  @override
  Future<List<String>> getAvailableDatabases({String? sportFilter}) async => [];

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
    await FirebaseMocks.setupFirebaseMocks(authenticatedUser: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (MethodCall methodCall) async => null,
    );
  });

  group('BasketballQuickEventBar', () {
    late Team myTeam;
    late Team opponentTeam;
    late Season season;
    late Game game;
    late Player player23;
    late Player player33;
    late List<QuickBasketballEventPayload> emittedPayloads;
    late int advancePeriodCount;

    setUp(() {
      SportStrategy.initialize(BasketballStrategy());
      emittedPayloads = [];
      advancePeriodCount = 0;

      myTeam = const Team(
        id: 1,
        fullName: 'Home Hawks',
        shortName: 'Hawks',
        color1: Colors.red,
      );
      opponentTeam = const Team(
        id: 2,
        fullName: 'Away Eagles',
        shortName: 'Eagles',
        color1: Colors.blue,
      );

      player23 = Player(
        id: 101,
        teamId: 1,
        seasonId: 10,
        firstName: 'Michael',
        lastName: 'Jordan',
        number: 23,
      );
      player33 = Player(
        id: 102,
        teamId: 1,
        seasonId: 10,
        firstName: 'Scottie',
        lastName: 'Pippen',
        number: 33,
      );

      season = Season(
        id: 10,
        name: '2026-27 Winter',
        teamId: 1,
      )
        ..team = myTeam
        ..players = [player33, player23];

      game = Game.initial(
        seasonId: 10,
        homeTeam: myTeam,
        awayTeam: opponentTeam,
      )..gameStatus = GameStatus.firstHalf; // 1st Quarter
    });

    tearDown(() {
      SportStrategy.initialize(SoccerStrategy());
    });

    Widget buildSubject({
      double textScale = 1.0,
    }) {
      return MaterialApp(
        builder: (context, child) {
          return MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
            ),
            child: child!,
          );
        },
        home: Scaffold(
          body: BasketballQuickEventBar(
            game: game,
            season: season,
            onQuickEvent: emittedPayloads.add,
            onAdvancePeriod: () {
              advancePeriodCount++;
            },
          ),
        ),
      );
    }

    testWidgets('renders all 13 basketball quick stat buttons without overflow',
        (tester) async {
      await tester.pumpWidget(buildSubject());

      for (final opt in [
        ...BasketballQuickEventBar.shotOptions,
        ...BasketballQuickEventBar.otherOptions,
      ]) {
        expect(find.byKey(ValueKey('quick_stat_${opt.id}')), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'logs opponent events immediately in 1 tap without opening player picker',
        (tester) async {
      await tester.pumpWidget(buildSubject());

      // Switch to Opponent
      await tester.tap(find.byKey(const ValueKey('quick_team_opponent')));
      await tester.pumpAndSettle();

      // Tap +2, 3PT Miss, Def Reb, TO, Foul in rapid succession
      await tester.tap(find.byKey(const ValueKey('quick_stat_2pt_made')));
      await tester.tap(find.byKey(const ValueKey('quick_stat_3pt_miss')));
      await tester.tap(find.byKey(const ValueKey('quick_stat_def_reb')));
      await tester.tap(find.byKey(const ValueKey('quick_stat_turnover')));
      await tester.tap(find.byKey(const ValueKey('quick_stat_foul')));
      await tester.pumpAndSettle();

      // No modal bottom sheet opened
      expect(find.byKey(const ValueKey('quick_picker_no_player')), findsNothing);

      expect(emittedPayloads.length, 5);
      expect(emittedPayloads[0].team.id, opponentTeam.id);
      expect(emittedPayloads[0].player, isNull);
      expect(emittedPayloads[0].eventType, 'Point');
      expect(emittedPayloads[0].eventData, 2);

      expect(emittedPayloads[1].eventType, 'Miss');
      expect(emittedPayloads[1].eventData, 3);

      expect(emittedPayloads[2].eventType, 'Rebound');
      expect(emittedPayloads[2].eventData, 3);

      expect(emittedPayloads[3].eventType, 'Turnover');
      expect(emittedPayloads[3].eventData, 0);

      expect(emittedPayloads[4].eventType, 'Foul');
      expect(emittedPayloads[4].eventData, 0);
    });

    testWidgets(
        'my team non-FG stat opens quick player picker and supports both player and Team / No Player',
        (tester) async {
      await tester.pumpWidget(buildSubject());

      // Tap Def Reb for My Team
      await tester.tap(find.byKey(const ValueKey('quick_stat_def_reb')));
      await tester.pumpAndSettle();

      expect(
          find.byKey(const ValueKey('quick_picker_no_player')), findsOneWidget);
      expect(find.text('#23'), findsOneWidget);
      expect(find.text('#33'), findsOneWidget);

      // Select #33 Pippen -> immediately saves in 1 tap (no assist step on rebounds)
      await tester.tap(find.byKey(ValueKey('quick_player_${player33.id}')));
      await tester.pumpAndSettle();

      expect(emittedPayloads.length, 1);
      expect(emittedPayloads.single.team.id, myTeam.id);
      expect(emittedPayloads.single.player?.id, player33.id);
      expect(emittedPayloads.single.eventType, 'Rebound');
      expect(emittedPayloads.single.eventData, 3);

      // Now tap Turnover and pick Team / No Player
      await tester.tap(find.byKey(const ValueKey('quick_stat_turnover')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('quick_picker_no_player')));
      await tester.pumpAndSettle();

      expect(emittedPayloads.length, 2);
      expect(emittedPayloads[1].team.id, myTeam.id);
      expect(emittedPayloads[1].player, isNull);
      expect(emittedPayloads[1].eventType, 'Turnover');
    });

    testWidgets(
        'my team 2PT/3PT made supports optional in-sheet assist or unassisted save',
        (tester) async {
      await tester.pumpWidget(buildSubject());

      // 1) Assisted 3PT: #23 Jordan assisted by #33 Pippen
      await tester.tap(find.byKey(const ValueKey('quick_stat_3pt_made')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(ValueKey('quick_player_${player23.id}')));
      await tester.pumpAndSettle();

      // Should transition to assist step without #23 in teammate list
      expect(
          find.byKey(const ValueKey('quick_picker_no_assist')), findsOneWidget);
      expect(find.byKey(ValueKey('quick_player_${player23.id}')), findsNothing);
      expect(
          find.byKey(ValueKey('quick_player_${player33.id}')), findsOneWidget);

      await tester.tap(find.byKey(ValueKey('quick_player_${player33.id}')));
      await tester.pumpAndSettle();

      expect(emittedPayloads.length, 1);
      expect(emittedPayloads[0].eventType, 'Point');
      expect(emittedPayloads[0].eventData, 3);
      expect(emittedPayloads[0].player?.id, player23.id);
      expect(emittedPayloads[0].assistPlayer?.id, player33.id);

      // 2) Unassisted 2PT: #33 Pippen -> No Assist
      await tester.tap(find.byKey(const ValueKey('quick_stat_2pt_made')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(ValueKey('quick_player_${player33.id}')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('quick_picker_no_assist')));
      await tester.pumpAndSettle();

      expect(emittedPayloads.length, 2);
      expect(emittedPayloads[1].eventType, 'Point');
      expect(emittedPayloads[1].eventData, 2);
      expect(emittedPayloads[1].player?.id, player33.id);
      expect(emittedPayloads[1].assistPlayer, isNull);
    });

    testWidgets(
        'supports collapse/expand toggle, period override, and wide/scaled layouts without overflow',
        (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(buildSubject(textScale: 1.4));
      expect(tester.takeException(), isNull);

      // Override period to 3rd Quarter (5)
      await tester.tap(find.byKey(const ValueKey('quick_period_selector')));
      await tester.pumpAndSettle();
      await tester
          .tap(find.widgetWithText(CheckedPopupMenuItem<int>, '3rd Quarter'));
      await tester.pumpAndSettle();

      // Log opponent FT with overridden period
      await tester.tap(find.byKey(const ValueKey('quick_team_opponent')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('quick_stat_ft_made')));
      await tester.pumpAndSettle();

      expect(emittedPayloads.single.periodOverride, 5);
      expect(emittedPayloads.single.eventType, 'Point');
      expect(emittedPayloads.single.eventData, 1);

      // Advance period via popup menu
      await tester.tap(find.byKey(const ValueKey('quick_period_selector')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(PopupMenuItem<int>, 'Advance Period'));
      await tester.pumpAndSettle();
      expect(advancePeriodCount, 1);

      // Collapse the bar
      await tester.tap(find.byKey(const ValueKey('quick_bar_collapse_toggle')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('quick_stat_ft_made')), findsNothing);

      // Wide tablet layout
      tester.view.physicalSize = const Size(900, 700);
      await tester.pumpWidget(buildSubject(textScale: 1.2));
      await tester.tap(find.byKey(const ValueKey('quick_bar_collapse_toggle')));
      await tester.pumpAndSettle();
      expect(find.text('+2 FG'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('hides quick bar when game has imported stats', (tester) async {
      game.allGameEvents = [
        GameEvent(
          id: 1,
          index: 1,
          player: player23,
          team: myTeam,
          game: game,
          seasonId: 10,
          eventType: 'Point',
          eventMinute: 0,
          eventPeriod: 1,
          eventUrls: '',
          eventData: 2,
          isFromImport: true,
        ),
      ];

      await tester.pumpWidget(buildSubject());
      expect(
          find.byKey(const ValueKey('basketball_quick_event_bar')), findsNothing);
    });

    testWidgets(
        'integrates end-to-end with GameView and BoxScoreWidget including auto-advance and Undo',
        (tester) async {
      final db = _InMemoryDatabaseProvider();
      DatabaseService.instance.setProvider(db);

      db.seed('Teams', '1', {
        'id': 1,
        'fullName': 'Home Hawks',
        'shortName': 'Hawks',
        'color1': Colors.red.toARGB32(),
        'color2': Colors.white.toARGB32(),
      });
      db.seed('Teams', '2', {
        'id': 2,
        'fullName': 'Away Eagles',
        'shortName': 'Eagles',
        'color1': Colors.blue.toARGB32(),
        'color2': Colors.white.toARGB32(),
      });
      db.seed('Players', '101', {
        'id': 101,
        'teamId': 1,
        'seasonId': 10,
        'firstName': 'Michael',
        'lastName': 'Jordan',
        'number': 23,
      });
      db.seed('Players', '102', {
        'id': 102,
        'teamId': 1,
        'seasonId': 10,
        'firstName': 'Scottie',
        'lastName': 'Pippen',
        'number': 33,
      });

      final liveGame = Game(
        id: 500,
        seasonId: 10,
        homeTeam: myTeam,
        awayTeam: opponentTeam,
        homeTeamScore: 0,
        awayTeamScore: 0,
        date: DateTime(2026, 11, 9),
        gameStatus: GameStatus.notStarted,
        description: '',
        gameLinks: '',
      );
      db.seed('Games', '500', {
        'id': 500,
        'seasonId': 10,
        'homeTeamId': 1,
        'awayTeamId': 2,
        'homeTeamScore': 0,
        'awayTeamScore': 0,
        'date': liveGame.date.toIso8601String(),
        'gameStatus': 0,
        'description': '',
        'gameLinks': '',
        'isScrimmage': 0,
      });

      final emitter = EventEmitter();

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => ResponsiveBreakpoints.builder(
            child: child!,
            breakpoints: const [
              Breakpoint(start: 0, end: 450, name: MOBILE),
              Breakpoint(start: 451, end: 800, name: TABLET),
              Breakpoint(start: 801, end: 1920, name: DESKTOP),
            ],
          ),
          home: Scaffold(
            body: Column(
              children: [
                BoxScoreWidget(game: liveGame, season: season),
                BasketballQuickEventBar(
                  game: liveGame,
                  season: season,
                  onQuickEvent: (payload) =>
                      emitter.emit('quickCreateBasketballEvent', null, payload),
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
          ),
        ),
      );
      Future<void> settleAsync() async {
        for (int i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 20));
        }
        await tester.pumpAndSettle();
      }

      await settleAsync();

      // 1) Game starts at Not Started -> tap Opponent +3 -> auto-advances to Q1 and scores 3
      await tester.tap(find.byKey(const ValueKey('quick_team_opponent')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('quick_stat_3pt_made')));
      await settleAsync();

      expect(liveGame.gameStatus, GameStatus.firstHalf);
      expect(liveGame.awayTeamScore, 3);
      expect(liveGame.homeTeamScore, 0);
      expect(find.text('Undo'), findsOneWidget);

      // Tap Undo -> reverts opponent 3PT score back to 0
      await tester.tap(find.text('Undo'));
      await settleAsync();
      expect(liveGame.awayTeamScore, 0);

      // 2) Switch to My Team -> tap +2 -> #23 Jordan assisted by #33 Pippen
      await tester.tap(find.byKey(const ValueKey('quick_team_mine')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('quick_stat_2pt_made')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('quick_player_${player23.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('quick_player_${player33.id}')));
      await settleAsync();

      expect(liveGame.homeTeamScore, 2);
      final savedEvents = db.rows('Events');
      final pointRow =
          savedEvents.firstWhere((r) => r['eventType'] == 'Point');
      final assistRow =
          savedEvents.firstWhere((r) => r['eventType'] == 'Assist');
      expect(pointRow['playerId'], player23.id);
      expect(pointRow['eventData'], 2);
      expect(assistRow['playerId'], player33.id);
      expect(assistRow['eventData'], pointRow['id']);
    });
  });
}
