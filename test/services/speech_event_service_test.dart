import 'package:flutter_test/flutter_test.dart';
import 'package:team_sync/features/games/models/game.dart';
import 'package:team_sync/features/players/models/player.dart';
import 'package:team_sync/features/sports/services/basketball_strategy.dart';
import 'package:team_sync/features/sports/services/soccer_strategy.dart';
import 'package:team_sync/features/sports/services/sport_strategy.dart';
import 'package:team_sync/features/teams/models/team.dart';
import 'package:team_sync/features/game_events/services/speech_event_service.dart';

void main() {
  group('SpeechEventService.parseEventTranscript', () {
    late Game mockGame;
    late List<Player> homePlayers;
    late List<Player> awayPlayers;

    setUp(() {
      SportStrategy.initialize(SoccerStrategy());
      final homeTeam = Team(id: 1, fullName: 'Home Team', shortName: 'Home');
      final awayTeam = Team(id: 2, fullName: 'Away Team', shortName: 'Away');

      mockGame = Game.initial(
        seasonId: 1,
        homeTeam: homeTeam,
        awayTeam: awayTeam,
      );

      homePlayers = [
        Player(id: 10, teamId: 1, seasonId: 1, firstName: 'Todd', lastName: 'Tarbox', number: 5),
        Player(id: 11, teamId: 1, seasonId: 1, firstName: 'John', lastName: 'Smith', number: 10),
        Player(id: 12, teamId: 1, seasonId: 1, firstName: 'Lionel', lastName: 'Messi', number: 10),
      ];

      awayPlayers = [
        Player(id: 20, teamId: 2, seasonId: 1, firstName: 'Cristiano', lastName: 'Ronaldo', number: 7),
      ];
    });

    test('should match player by full name', () async {
      final event = await SpeechEventService.instance.parseEventTranscript(
        'goal by Todd Tarbox',
        mockGame,
        1,
        testHomePlayers: homePlayers,
        testAwayPlayers: awayPlayers,
      );

      expect(event, isNotNull);
      expect(event!.eventType, 'Shot');
      expect(event.eventData, 0); // Goal
      expect(event.player, isNotNull);
      expect(event.player!.id, 10);
      expect(event.team.id, 1);
    });

    test('should match player by first name only', () async {
      final event = await SpeechEventService.instance.parseEventTranscript(
        'foul on Todd',
        mockGame,
        1,
        testHomePlayers: homePlayers,
        testAwayPlayers: awayPlayers,
      );

      expect(event, isNotNull);
      expect(event!.eventType, 'Foul');
      expect(event.player, isNotNull);
      expect(event.player!.id, 10);
      expect(event.team.id, 1);
    });

    test('should match player by last name only', () async {
      final event = await SpeechEventService.instance.parseEventTranscript(
        'save by Tarbox',
        mockGame,
        1,
        testHomePlayers: homePlayers,
        testAwayPlayers: awayPlayers,
      );

      expect(event, isNotNull);
      expect(event!.eventType, 'Save');
      expect(event.player, isNotNull);
      expect(event.player!.id, 10);
      expect(event.team.id, 1);
    });

    test('should match player by number', () async {
      final event = await SpeechEventService.instance.parseEventTranscript(
        'goal number five',
        mockGame,
        1,
        testHomePlayers: homePlayers,
        testAwayPlayers: awayPlayers,
      );

      expect(event, isNotNull);
      expect(event!.eventType, 'Shot');
      expect(event.player, isNotNull);
      expect(event.player!.id, 10);
      expect(event.team.id, 1);
    });
    
    test('should match away player by name', () async {
      final event = await SpeechEventService.instance.parseEventTranscript(
        'yellow card Cristiano',
        mockGame,
        1,
        testHomePlayers: homePlayers,
        testAwayPlayers: awayPlayers,
      );

      expect(event, isNotNull);
      expect(event!.eventType, 'Card');
      expect(event.eventData, 1);
      expect(event.player, isNotNull);
      expect(event.player!.id, 20);
      expect(event.team.id, 2);
    });
    
    test('should correctly handle no player found', () async {
      final event = await SpeechEventService.instance.parseEventTranscript(
        'goal', // Just goal, no name
        mockGame,
        1,
        testHomePlayers: homePlayers,
        testAwayPlayers: awayPlayers,
      );

      expect(event, isNotNull);
      // No player explicitly defined in the speech text
      expect(event!.player, isNull);
    });
  });

  group('SpeechEventService.parseEventTranscript (Basketball)', () {
    late Game mockGame;
    late List<Player> homePlayers;
    late List<Player> awayPlayers;

    setUp(() {
      SportStrategy.initialize(BasketballStrategy());
      final homeTeam = Team(id: 1, fullName: 'Home Team', shortName: 'Home');
      final awayTeam = Team(id: 2, fullName: 'Away Team', shortName: 'Away');

      mockGame = Game.initial(
        seasonId: 1,
        homeTeam: homeTeam,
        awayTeam: awayTeam,
      );

      homePlayers = [
        Player(id: 10, teamId: 1, seasonId: 1, firstName: 'Todd', lastName: 'Tarbox', number: 5),
        Player(id: 11, teamId: 1, seasonId: 1, firstName: 'John', lastName: 'Smith', number: 3),
      ];

      awayPlayers = [
        Player(id: 20, teamId: 2, seasonId: 1, firstName: 'Stephen', lastName: 'Curry', number: 30),
      ];
    });

    tearDown(() {
      SportStrategy.initialize(SoccerStrategy());
    });

    test('should parse made and missed 3PT shots', () async {
      final made = await SpeechEventService.instance.parseEventTranscript(
        'three pointer by Todd Tarbox',
        mockGame,
        1,
        testHomePlayers: homePlayers,
        testAwayPlayers: awayPlayers,
      );
      expect(made, isNotNull);
      expect(made!.eventType, 'Point');
      expect(made.eventData, 3);
      expect(made.player?.id, 10);

      final missed = await SpeechEventService.instance.parseEventTranscript(
        'missed 3pt Stephen Curry',
        mockGame,
        1,
        testHomePlayers: homePlayers,
        testAwayPlayers: awayPlayers,
      );
      expect(missed, isNotNull);
      expect(missed!.eventType, 'Miss');
      expect(missed.eventData, 3);
      expect(missed.player?.id, 20);
      expect(missed.team.id, 2);
    });

    test('should parse made and missed 2PT shots including player #3', () async {
      final layup = await SpeechEventService.instance.parseEventTranscript(
        'layup number three',
        mockGame,
        1,
        testHomePlayers: homePlayers,
        testAwayPlayers: awayPlayers,
      );
      expect(layup, isNotNull);
      expect(layup!.eventType, 'Point');
      expect(layup.eventData, 2);
      expect(layup.player?.id, 11);

      final missed = await SpeechEventService.instance.parseEventTranscript(
        'missed shot Todd',
        mockGame,
        1,
        testHomePlayers: homePlayers,
        testAwayPlayers: awayPlayers,
      );
      expect(missed, isNotNull);
      expect(missed!.eventType, 'Miss');
      expect(missed.eventData, 2);
      expect(missed.player?.id, 10);
    });

    test('should parse made and missed free throws', () async {
      final made = await SpeechEventService.instance.parseEventTranscript(
        'free throw Todd',
        mockGame,
        1,
        testHomePlayers: homePlayers,
        testAwayPlayers: awayPlayers,
      );
      expect(made, isNotNull);
      expect(made!.eventType, 'Point');
      expect(made.eventData, 1);

      final missed = await SpeechEventService.instance.parseEventTranscript(
        'missed foul shot Todd',
        mockGame,
        1,
        testHomePlayers: homePlayers,
        testAwayPlayers: awayPlayers,
      );
      expect(missed, isNotNull);
      expect(missed!.eventType, 'Miss');
      expect(missed.eventData, 1);
    });

    test('should parse offensive and defensive rebounds', () async {
      final offReb = await SpeechEventService.instance.parseEventTranscript(
        'offensive rebound Tarbox',
        mockGame,
        1,
        testHomePlayers: homePlayers,
        testAwayPlayers: awayPlayers,
      );
      expect(offReb, isNotNull);
      expect(offReb!.eventType, 'Rebound');
      expect(offReb.eventData, 2);
      expect(offReb.player?.id, 10);

      final defReb = await SpeechEventService.instance.parseEventTranscript(
        'rebound Smith',
        mockGame,
        1,
        testHomePlayers: homePlayers,
        testAwayPlayers: awayPlayers,
      );
      expect(defReb, isNotNull);
      expect(defReb!.eventType, 'Rebound');
      expect(defReb.eventData, 3);
      expect(defReb.player?.id, 11);
    });

    test('should parse assist, steal, block, turnover, and foul', () async {
      for (final entry in {
        'assist Todd': 'Assist',
        'steal number five': 'Steal',
        'block by Smith': 'Block',
        'turnover Todd': 'Turnover',
        'foul on Curry': 'Foul',
      }.entries) {
        final event = await SpeechEventService.instance.parseEventTranscript(
          entry.key,
          mockGame,
          1,
          testHomePlayers: homePlayers,
          testAwayPlayers: awayPlayers,
        );
        expect(event, isNotNull, reason: 'Failed for "${entry.key}"');
        expect(event!.eventType, entry.value);
        expect(event.eventData, 0);
      }
    });
  });
}
