import 'package:eventify/eventify.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:responsive_framework/responsive_framework.dart';
import 'package:team_sync/core/services/database_service.dart';
import 'package:team_sync/features/game_events/models/game_event.dart';
import 'package:team_sync/features/games/models/game.dart';
import 'package:team_sync/features/games/widgets/box_score_widget.dart';
import 'package:team_sync/features/games/widgets/game_view.dart';
import 'package:team_sync/features/games/widgets/soccer_quick_event_bar.dart';
import 'package:team_sync/features/players/models/player.dart';
import 'package:team_sync/features/seasons/models/season.dart';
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

  group('SoccerQuickEventBar', () {
    late Team myTeam;
    late Team opponentTeam;
    late Season season;
    late Game game;
    late Player player10;
    late Player player7;
    late List<QuickSoccerEventPayload> emittedPayloads;
    late int advancePeriodCount;

    setUp(() {
      SportStrategy.initialize(SoccerStrategy());
      emittedPayloads = [];
      advancePeriodCount = 0;

      myTeam = const Team(
        id: 1,
        fullName: 'Home United',
        shortName: 'United',
        color1: Colors.green,
      );
      opponentTeam = const Team(
        id: 2,
        fullName: 'Away City',
        shortName: 'City',
        color1: Colors.blue,
      );

      player10 = Player(
        id: 101,
        teamId: 1,
        seasonId: 10,
        firstName: 'Lionel',
        lastName: 'Messi',
        number: 10,
      );
      player7 = Player(
        id: 102,
        teamId: 1,
        seasonId: 10,
        firstName: 'Kylian',
        lastName: 'Mbappe',
        number: 7,
      );

      season = Season(
        id: 10,
        name: '2026 Fall',
        teamId: 1,
      )
        ..team = myTeam
        ..players = [player10, player7];

      game = Game.initial(
        seasonId: 10,
        homeTeam: myTeam,
        awayTeam: opponentTeam,
      )..gameStatus = GameStatus.firstHalf; // 1st Half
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
          body: SoccerQuickEventBar(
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

    testWidgets('renders all 13 soccer quick stat buttons without overflow',
        (tester) async {
      await tester.pumpWidget(buildSubject());

      for (final opt in [
        ...SoccerQuickEventBar.shotOptions,
        ...SoccerQuickEventBar.otherOptions,
      ]) {
        expect(find.byKey(ValueKey('quick_stat_${opt.id}')), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'logs opponent non-goal events immediately in 1 tap and prompts for minute on opponent goals',
        (tester) async {
      await tester.pumpWidget(buildSubject());

      // Switch to Opponent
      await tester.tap(find.byKey(const ValueKey('quick_team_opponent')));
      await tester.pumpAndSettle();

      // Tap Goal -> opens minute sheet (not player picker)
      await tester.tap(find.byKey(const ValueKey('quick_stat_goal')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('quick_picker_no_player')), findsNothing);
      expect(find.byKey(const ValueKey('quick_picker_minute_input')),
          findsOneWidget);
      await tester.enterText(
          find.byKey(const ValueKey('quick_picker_minute_input')), '34');
      await tester.tap(find.byKey(const ValueKey('quick_picker_save_goal')));
      await tester.pumpAndSettle();

      // Tap Shot Saved, Off Target, Corner, Yellow Card in rapid succession (1 tap each)
      await tester.tap(find.byKey(const ValueKey('quick_stat_shot_saved')));
      await tester.tap(find.byKey(const ValueKey('quick_stat_shot_off')));
      await tester.tap(find.byKey(const ValueKey('quick_stat_corner')));
      await tester.tap(find.byKey(const ValueKey('quick_stat_yellow_card')));
      await tester.pumpAndSettle();

      // No modal bottom sheet opened
      expect(find.byKey(const ValueKey('quick_picker_no_player')), findsNothing);
      expect(
          find.byKey(const ValueKey('quick_picker_minute_input')), findsNothing);

      expect(emittedPayloads.length, 5);
      expect(emittedPayloads[0].team.id, opponentTeam.id);
      expect(emittedPayloads[0].player, isNull);
      expect(emittedPayloads[0].eventType, 'Shot');
      expect(emittedPayloads[0].eventData, ShotResult.goal.index);
      expect(emittedPayloads[0].eventMinute, 34);

      expect(emittedPayloads[1].eventType, 'Shot');
      expect(emittedPayloads[1].eventData, ShotResult.onTargetSave.index);
      expect(emittedPayloads[1].eventMinute, -1);

      expect(emittedPayloads[2].eventType, 'Shot');
      expect(emittedPayloads[2].eventData, ShotResult.offTarget.index);

      expect(emittedPayloads[3].eventType, 'Corner');
      expect(emittedPayloads[3].eventData, 0);

      expect(emittedPayloads[4].eventType, 'Card');
      expect(emittedPayloads[4].eventData, 0);
    });

    testWidgets(
        'my team non-goal stat opens quick player picker and supports both player and Team / No Player',
        (tester) async {
      await tester.pumpWidget(buildSubject());

      // Tap Save for My Team
      await tester.tap(find.byKey(const ValueKey('quick_stat_save')));
      await tester.pumpAndSettle();

      expect(
          find.byKey(const ValueKey('quick_picker_no_player')), findsOneWidget);
      expect(
          find.byKey(const ValueKey('quick_picker_minute_input')), findsNothing);
      expect(find.text('#7'), findsOneWidget);
      expect(find.text('#10'), findsOneWidget);

      // Select #7 Mbappe -> immediately saves in 1 tap
      await tester.tap(find.byKey(ValueKey('quick_player_${player7.id}')));
      await tester.pumpAndSettle();

      expect(emittedPayloads.length, 1);
      expect(emittedPayloads.single.team.id, myTeam.id);
      expect(emittedPayloads.single.player?.id, player7.id);
      expect(emittedPayloads.single.eventType, 'Save');
      expect(emittedPayloads.single.eventData, 0);

      // Now tap Corner and pick Team / No Player
      await tester.tap(find.byKey(const ValueKey('quick_stat_corner')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('quick_picker_no_player')));
      await tester.pumpAndSettle();

      expect(emittedPayloads.length, 2);
      expect(emittedPayloads[1].team.id, myTeam.id);
      expect(emittedPayloads[1].player, isNull);
      expect(emittedPayloads[1].eventType, 'Corner');
    });

    testWidgets(
        'my team Goal supports event minute, optional in-sheet assist, unassisted save, PK Goal, and Own Goal',
        (tester) async {
      await tester.pumpWidget(buildSubject());

      // 1) Assisted Goal with minute: #10 Messi assisted by #7 Mbappe at 23'
      await tester.tap(find.byKey(const ValueKey('quick_stat_goal')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('quick_picker_minute_input')),
          findsOneWidget);
      await tester.enterText(
          find.byKey(const ValueKey('quick_picker_minute_input')), '23');
      await tester.tap(find.byKey(ValueKey('quick_player_${player10.id}')));
      await tester.pumpAndSettle();

      // Should transition to assist step without #10 in teammate list
      expect(
          find.byKey(const ValueKey('quick_picker_no_assist')), findsOneWidget);
      expect(find.byKey(ValueKey('quick_player_${player10.id}')), findsNothing);
      expect(
          find.byKey(ValueKey('quick_player_${player7.id}')), findsOneWidget);

      await tester.tap(find.byKey(ValueKey('quick_player_${player7.id}')));
      await tester.pumpAndSettle();

      expect(emittedPayloads.length, 1);
      expect(emittedPayloads[0].eventType, 'Shot');
      expect(emittedPayloads[0].eventData, ShotResult.goal.index);
      expect(emittedPayloads[0].eventMinute, 23);
      expect(emittedPayloads[0].player?.id, player10.id);
      expect(emittedPayloads[0].assistPlayer?.id, player7.id);

      // 2) Unassisted Goal with minute left blank -> defaults to -1
      await tester.tap(find.byKey(const ValueKey('quick_stat_goal')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(ValueKey('quick_player_${player7.id}')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('quick_picker_no_assist')));
      await tester.pumpAndSettle();

      expect(emittedPayloads.length, 2);
      expect(emittedPayloads[1].eventType, 'Shot');
      expect(emittedPayloads[1].eventData, ShotResult.goal.index);
      expect(emittedPayloads[1].eventMinute, -1);
      expect(emittedPayloads[1].player?.id, player7.id);
      expect(emittedPayloads[1].assistPlayer, isNull);

      // 3) Own Goal with minute entered (67')
      await tester.tap(find.byKey(const ValueKey('quick_stat_goal')));
      await tester.pumpAndSettle();

      await tester.enterText(
          find.byKey(const ValueKey('quick_picker_minute_input')), '67');
      await tester.tap(find.byKey(const ValueKey('quick_picker_own_goal')));
      await tester.pumpAndSettle();

      expect(emittedPayloads.length, 3);
      expect(emittedPayloads[2].eventType, 'Shot');
      expect(emittedPayloads[2].eventData, ShotResult.goal.index);
      expect(emittedPayloads[2].eventMinute, 67);
      expect(emittedPayloads[2].player?.id, -2);
      expect(emittedPayloads[2].assistPlayer, isNull);

      // 4) PK Goal with minute entered (81')
      await tester.tap(find.byKey(const ValueKey('quick_stat_pk_goal')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('quick_picker_minute_input')),
          findsOneWidget);
      await tester.enterText(
          find.byKey(const ValueKey('quick_picker_minute_input')), '81');
      await tester.tap(find.byKey(ValueKey('quick_player_${player10.id}')));
      await tester.pumpAndSettle();

      expect(emittedPayloads.length, 4);
      expect(emittedPayloads[3].eventType, 'PenaltyKick');
      expect(emittedPayloads[3].eventData, ShotResult.goal.index);
      expect(emittedPayloads[3].eventMinute, 81);
      expect(emittedPayloads[3].player?.id, player10.id);
    });

    testWidgets(
        'supports collapse/expand toggle, period override, and wide/scaled layouts without overflow',
        (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(buildSubject(textScale: 1.4));
      expect(tester.takeException(), isNull);

      // Override period to 2nd Half (3)
      await tester.tap(find.byKey(const ValueKey('quick_period_selector')));
      await tester.pumpAndSettle();
      await tester
          .tap(find.widgetWithText(CheckedPopupMenuItem<int>, '2nd Half'));
      await tester.pumpAndSettle();

      // Log opponent PK Goal with overridden period and entered minute
      await tester.tap(find.byKey(const ValueKey('quick_team_opponent')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('quick_stat_pk_goal')));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const ValueKey('quick_picker_minute_input')), '52');
      await tester.tap(find.byKey(const ValueKey('quick_picker_save_goal')));
      await tester.pumpAndSettle();

      expect(emittedPayloads.single.periodOverride, 3);
      expect(emittedPayloads.single.eventType, 'PenaltyKick');
      expect(emittedPayloads.single.eventData, ShotResult.goal.index);
      expect(emittedPayloads.single.eventMinute, 52);

      // Advance period via popup menu
      await tester.tap(find.byKey(const ValueKey('quick_period_selector')));
      await tester.pumpAndSettle();
      await tester
          .tap(find.widgetWithText(PopupMenuItem<int>, 'Advance Period'));
      await tester.pumpAndSettle();
      expect(advancePeriodCount, 1);

      // Collapse the bar
      await tester.tap(find.byKey(const ValueKey('quick_bar_collapse_toggle')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('quick_stat_pk_goal')), findsNothing);

      // Wide tablet layout
      tester.view.physicalSize = const Size(900, 700);
      await tester.pumpWidget(buildSubject(textScale: 1.2));
      await tester.tap(find.byKey(const ValueKey('quick_bar_collapse_toggle')));
      await tester.pumpAndSettle();
      expect(find.text('+Goal'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('hides quick bar when game has imported stats', (tester) async {
      game.allGameEvents = [
        GameEvent(
          id: 1,
          index: 1,
          player: player10,
          team: myTeam,
          game: game,
          seasonId: 10,
          eventType: 'Shot',
          eventMinute: 0,
          eventPeriod: 1,
          eventUrls: '',
          eventData: 0,
          isFromImport: true,
        ),
      ];

      await tester.pumpWidget(buildSubject());
      expect(
          find.byKey(const ValueKey('soccer_quick_event_bar')), findsNothing);
    });

    testWidgets(
        'integrates end-to-end with GameView and BoxScoreWidget including auto-advance, auto-save on Shot Saved, and Undo',
        (tester) async {
      final db = _InMemoryDatabaseProvider();
      DatabaseService.instance.setProvider(db);

      db.seed('Teams', '1', {
        'id': 1,
        'fullName': 'Home United',
        'shortName': 'United',
        'color1': Colors.green.toARGB32(),
        'color2': Colors.white.toARGB32(),
      });
      db.seed('Teams', '2', {
        'id': 2,
        'fullName': 'Away City',
        'shortName': 'City',
        'color1': Colors.blue.toARGB32(),
        'color2': Colors.white.toARGB32(),
      });
      db.seed('Players', '101', {
        'id': 101,
        'teamId': 1,
        'seasonId': 10,
        'firstName': 'Lionel',
        'lastName': 'Messi',
        'number': 10,
      });
      db.seed('Players', '102', {
        'id': 102,
        'teamId': 1,
        'seasonId': 10,
        'firstName': 'Kylian',
        'lastName': 'Mbappe',
        'number': 7,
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
                SoccerQuickEventBar(
                  game: liveGame,
                  season: season,
                  onQuickEvent: (payload) =>
                      emitter.emit('quickCreateSoccerEvent', null, payload),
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

      // 1) Game starts at Not Started -> tap Opponent Goal -> enter minute 12 -> auto-advances to 1st Half and scores 1
      await tester.tap(find.byKey(const ValueKey('quick_team_opponent')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('quick_stat_goal')));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const ValueKey('quick_picker_minute_input')), '12');
      await tester.tap(find.byKey(const ValueKey('quick_picker_save_goal')));
      await settleAsync();

      expect(liveGame.gameStatus, GameStatus.firstHalf);
      expect(liveGame.awayTeamScore, 1);
      expect(liveGame.homeTeamScore, 0);
      expect(find.text('Undo'), findsOneWidget);
      expect(
        db.rows('Events').firstWhere((r) => r['eventType'] == 'Shot')['eventMinute'],
        12,
      );

      // Tap Undo -> reverts opponent goal back to 0
      await tester.tap(find.text('Undo'));
      await settleAsync();
      expect(liveGame.awayTeamScore, 0);

      // 2) Tap Opponent Shot Saved -> creates Opponent Shot (Saved) + auto-creates My Team Save without opening dialog
      await tester.tap(find.byKey(const ValueKey('quick_stat_shot_saved')));
      await settleAsync();
      expect(
          db.rows('Events').where((r) => r['eventType'] == 'Shot').length, 1);
      expect(
          db.rows('Events').where((r) => r['eventType'] == 'Save').length, 1);

      // Undo removes both Shot and auto-created Save
      await tester.tap(find.text('Undo'));
      await settleAsync();
      expect(
          db.rows('Events').where((r) => r['eventType'] == 'Shot').length, 0);
      expect(
          db.rows('Events').where((r) => r['eventType'] == 'Save').length, 0);

      // 3) Switch to My Team -> tap Goal -> enter minute 41 -> #10 Messi assisted by #7 Mbappe
      await tester.tap(find.byKey(const ValueKey('quick_team_mine')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('quick_stat_goal')));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const ValueKey('quick_picker_minute_input')), '41');
      await tester.tap(find.byKey(ValueKey('quick_player_${player10.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('quick_player_${player7.id}')));
      await settleAsync();

      expect(liveGame.homeTeamScore, 1);
      final savedEvents = db.rows('Events');
      final goalRow = savedEvents.firstWhere((r) => r['eventType'] == 'Shot');
      final assistRow =
          savedEvents.firstWhere((r) => r['eventType'] == 'Assist');
      expect(goalRow['playerId'], player10.id);
      expect(goalRow['eventData'], ShotResult.goal.index);
      expect(goalRow['eventMinute'], 41);
      expect(assistRow['playerId'], player7.id);
      expect(assistRow['eventData'], goalRow['id']);
      expect(assistRow['eventMinute'], 41);
    });
  });
}
