import 'package:flutter_test/flutter_test.dart';
import 'package:team_sync/features/game_events/models/game_event.dart';
import 'package:team_sync/features/games/models/game.dart';
import 'package:team_sync/features/players/models/player.dart';
import 'package:team_sync/features/sports/services/basketball_strategy.dart';
import 'package:team_sync/features/sports/services/soccer_strategy.dart';
import 'package:team_sync/features/sports/services/sport_strategy.dart';
import 'package:team_sync/features/teams/models/team.dart';

void main() {
  group('BasketballStrategy & Basketball Game Events', () {
    late Team homeTeam;
    late Team awayTeam;
    late Game game;
    late Player player;

    setUp(() {
      SportStrategy.initialize(BasketballStrategy());
      homeTeam = Team(id: 1, fullName: 'Home Hoops', shortName: 'Home');
      awayTeam = Team(id: 2, fullName: 'Away Hoops', shortName: 'Away');
      game = Game.initial(
        seasonId: 1,
        homeTeam: homeTeam,
        awayTeam: awayTeam,
      );
      player = Player(
        id: 10,
        teamId: 1,
        seasonId: 1,
        firstName: 'Todd',
        lastName: 'Tarbox',
        number: 23,
      );
    });

    tearDown(() {
      SportStrategy.initialize(SoccerStrategy());
    });

    test('formats basketball events and results without duplicate player names', () {
      GameEvent makeEvent(String type, int data) => GameEvent(
            id: 1,
            index: 1,
            player: player,
            team: homeTeam,
            game: game,
            seasonId: 1,
            eventType: type,
            eventMinute: -1,
            eventPeriod: 1,
            eventUrls: '',
            eventData: data,
          );

      expect(makeEvent('Point', 2).display, '2PT Made');
      expect(makeEvent('Miss', 2).display, '2PT Missed');
      expect(makeEvent('Point', 3).display, '3PT Made');
      expect(makeEvent('Miss', 3).display, '3PT Missed');
      expect(makeEvent('Point', 1).display, 'FT Made');
      expect(makeEvent('Miss', 1).display, 'FT Missed');
      expect(makeEvent('Rebound', 3).display, 'Defensive Rebound');
      expect(makeEvent('Rebound', 2).display, 'Offensive Rebound');
      expect(makeEvent('Assist', 0).display, 'Assist');
      expect(makeEvent('Steal', 0).display, 'Steal');
      expect(makeEvent('Block', 0).display, 'Block');
      expect(makeEvent('Turnover', 0).display, 'Turnover');
      expect(makeEvent('Foul', 0).display, 'Foul');
    });

    test('formats basketball Period events and GameStatus display without recursion', () {
      expect(GameStatus.firstHalf.display, '1st Quarter');
      expect(GameStatus.halftime.display, 'End of 1st');
      expect(GameStatus.secondHalf.display, '2nd Quarter');
      expect(GameStatus.overtimeNotStarted.display, 'Halftime');
      expect(GameStatus.firstHalfOvertime.display, '3rd Quarter');
      expect(GameStatus.overtimeHalftime.display, 'End of 3rd');
      expect(GameStatus.secondHalfOvertime.display, '4th Quarter');
      expect(GameStatus.shootout.display, 'Overtime');
      expect(GameStatus.gameFinal.display, 'Final');
      expect(GameStatus.gameFinalOT.display, 'Final - OT');

      final periodEvent = Period(
        id: 1,
        index: 1,
        player: null,
        team: homeTeam,
        game: game,
        seasonId: 1,
        eventType: 'Period',
        eventMinute: -1,
        eventPeriod: 5,
        eventUrls: '',
        eventData: 5,
      );
      expect(periodEvent.display, '3rd Quarter');

      // Verify Soccer GameStatus remains unchanged when switched back
      SportStrategy.initialize(SoccerStrategy());
      expect(GameStatus.firstHalf.display, '1st Half');
      expect(GameStatus.secondHalf.display, '2nd Half');
      expect(GameStatus.shootout.display, 'Shootout');
      expect(GameStatus.gameFinalPKs.display, 'Final - PKs');
    });

    test('calculates basketball season stats accurately for 1PT, 2PT, 3PT, misses, and rebounds', () {
      final events = [
        {'teamId': 1, 'playerId': 10, 'eventType': 'Point', 'eventData': 3},
        {'teamId': 1, 'playerId': 10, 'eventType': 'Miss', 'eventData': 3},
        {'teamId': 1, 'playerId': 10, 'eventType': 'Point', 'eventData': 2},
        {'teamId': 1, 'playerId': 10, 'eventType': 'Point', 'eventData': 1},
        {'teamId': 1, 'playerId': 10, 'eventType': 'Rebound', 'eventData': 2},
        {'teamId': 1, 'playerId': 10, 'eventType': 'Rebound', 'eventData': 3},
        {'teamId': 1, 'playerId': 10, 'eventType': 'Assist', 'eventData': 99},
        {'teamId': 1, 'playerId': 10, 'eventType': 'Steal', 'eventData': 0},
        {'teamId': 1, 'playerId': 10, 'eventType': 'Block', 'eventData': 0},
        {'teamId': 1, 'playerId': 10, 'eventType': 'Turnover', 'eventData': 0},
        {'teamId': 1, 'playerId': 10, 'eventType': 'Foul', 'eventData': 0},
        {'teamId': 2, 'playerId': -1, 'eventType': 'Point', 'eventData': 3},
        {'teamId': 2, 'playerId': -1, 'eventType': 'Point', 'eventData': 2},
      ];

      final stats = SportStrategy.current.createSeasonStats(1, 1, events);
      expect(stats.teamStat('points'), 6); // 3 + 2 + 1
      expect(stats.opponentStat('points'), 5); // 3 + 2
      expect(stats.playerStats['points']?[10], 6);
      expect(stats.teamStat('3_pointers'), 1);
      expect(stats.teamStat('3_point_percentage'), 50);
      expect(stats.teamStat('2_pointers'), 1);
      expect(stats.teamStat('2_point_percentage'), 100);
      expect(stats.teamStat('free_throws'), 1);
      expect(stats.teamStat('free_throw_percentage'), 100);
      expect(stats.teamStat('rebounds'), 2);
      expect(stats.teamStat('off_rebounds'), 1);
      expect(stats.teamStat('def_rebounds'), 1);
      expect(stats.teamStat('assists'), 1);
      expect(stats.teamStat('steals'), 1);
      expect(stats.teamStat('blocks'), 1);
      expect(stats.teamStat('turnovers'), 1);
      expect(stats.teamStat('fouls'), 1);
    });

    test('computes running basketball score via Game.getScore(atEvent:)', () {
      final firstBasket = GameEvent(
        id: 1,
        index: 1,
        player: player,
        team: homeTeam,
        game: game,
        seasonId: 1,
        eventType: 'Point',
        eventMinute: -1,
        eventPeriod: 1,
        eventUrls: '',
        eventData: 3,
      );
      final awayBasket = GameEvent(
        id: 2,
        index: 2,
        player: null,
        team: awayTeam,
        game: game,
        seasonId: 1,
        eventType: 'Point',
        eventMinute: -1,
        eventPeriod: 1,
        eventUrls: '',
        eventData: 2,
      );
      final secondHomeBasket = GameEvent(
        id: 3,
        index: 3,
        player: player,
        team: homeTeam,
        game: game,
        seasonId: 1,
        eventType: 'Point',
        eventMinute: -1,
        eventPeriod: 3,
        eventUrls: '',
        eventData: 2,
      );

      game.scoringEvents = [firstBasket, awayBasket, secondHomeBasket];

      expect(game.getScore(1, atEvent: firstBasket), '3 - 0');
      expect(game.getScore(1, atEvent: awayBasket), '3 - 2');
      expect(game.getScore(1, atEvent: secondHomeBasket), '5 - 2');
      expect(game.getScore(1), '5 - 2');
    });
  });
}

