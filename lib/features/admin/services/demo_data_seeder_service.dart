import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:team_sync/core/services/database_service.dart';
import 'package:team_sync/features/game_events/models/game_event.dart';
import 'package:team_sync/features/games/models/game.dart';
import 'package:team_sync/features/sports/services/sport_strategy.dart';
import 'package:team_sync/features/teams/models/team.dart';

/// Service for managing the App Store / Play Store review demo account
/// and seeding realistic Soccer and Basketball demo databases.
class DemoDataSeederService {
  static final DemoDataSeederService instance =
      DemoDataSeederService._internal();

  DemoDataSeederService._internal();

  /// Recommended demo account credentials for App Store Connect Review Notes.
  static const String defaultReviewEmail = 'applereview@teamsync.app';
  static const String defaultReviewPassword = 'TeamSyncReview2026!';

  static const String soccerDemoDbName = 'demo_soccer';
  static const String basketballDemoDbName = 'demo_basketball';

  static const Set<String> demoEmails = {
    'applereview@teamsync.app',
    'demo@teamsync.app',
    'review@teamsync.app',
  };

  /// Returns true if [email] is recognized as a review/demo account.
  static bool isDemoEmail(String? email) {
    if (email == null || email.trim().isEmpty) return false;
    final normalized = email.trim().toLowerCase();
    if (demoEmails.contains(normalized)) return true;
    return normalized.startsWith('applereview@') ||
        normalized.startsWith('demo@');
  }

  /// Returns true if the currently authenticated Firebase user is a demo account.
  bool get isDemoAccount =>
      isDemoEmail(FirebaseAuth.instance.currentUser?.email);

  /// Database name for a given sport ('soccer' or 'basketball').
  static String demoDbNameForSport(String sportId) {
    return sportId == 'basketball' ? basketballDemoDbName : soccerDemoDbName;
  }

  /// Seeds both Soccer and Basketball demo databases for the signed-in account,
  /// then leaves the current sport's demo database open and saved as `last_db_used`.
  Future<String> seedBothSportsDemoDatabases() async {
    final currentSport = SportStrategy.current.sportId;
    final otherSport = currentSport == 'basketball' ? 'soccer' : 'basketball';

    // Seed the other sport first, then the current sport so the active sport stays open.
    await seedDemoDatabaseForSport(otherSport);
    final activeDbName = await seedDemoDatabaseForSport(currentSport);
    return activeDbName;
  }

  /// Seeds the demo database for [sportId] ('soccer' or 'basketball'), leaves it open,
  /// and records it as `last_db_used`.
  Future<String> seedDemoDatabaseForSport(String sportId) async {
    final dbName = demoDbNameForSport(sportId);
    final opened = await DatabaseService.instance.open(
      dbName,
      createWithSportId: sportId,
    );
    if (!opened) {
      throw Exception('Failed to open cloud database "$dbName" for seeding.');
    }

    // Clear existing tables in this demo database before re-seeding
    for (final table in const [
      'Teams',
      'Seasons',
      'Players',
      'Games',
      'Events',
      'TeamAccomplishments',
      'TeamAwards',
      'PlayerAwards',
      'BestGameStats',
    ]) {
      try {
        final existing = await DatabaseService.instance.query(table);
        for (final row in existing) {
          final key = row['_key']?.toString() ?? row['id']?.toString();
          if (key != null && key.isNotEmpty) {
            await DatabaseService.instance.delete(table, key: key);
          }
        }
      } catch (_) {
        // Ignore errors when clearing empty tables
      }
    }

    Team.clearCache();

    if (sportId == 'basketball') {
      await _seedBasketballData();
    } else {
      await _seedSoccerData();
    }

    Team.clearCache();

    try {
      const storage = FlutterSecureStorage();
      await storage.write(key: 'last_db_used', value: dbName);
    } catch (_) {
      // Ignore secure storage errors in test environments
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('isFirstLaunch', false);
      await prefs.setBool('hasSeenNoDatabasePrompt', true);
      await prefs.setBool('team_recent_games_expanded', true);
      await prefs.setBool('team_analytics_expanded', true);
      await prefs.setBool('team_accomplishments_expanded', true);
    } catch (_) {
      // Ignore shared preferences errors
    }

    return dbName;
  }

  Future<void> _insertRow(
    String table,
    String key,
    Map<String, dynamic> data,
  ) async {
    await DatabaseService.instance.insert(table, data, key: key);
  }

  Future<void> _seedSoccerData() async {
    final db = DatabaseService.instance;
    final uid = FirebaseAuth.instance.currentUser?.uid;

    const greenColor = Color(0xFF1B5E20);
    const goldColor = Color(0xFFF9A825);

    final teams = [
      (
        1,
        'Metro United FC',
        'United FC',
        greenColor.toARGB32(),
        goldColor.toARGB32(),
        '2x State Cup Champions • Varsity Boys Soccer',
      ),
      (
        2,
        'Westside Wanderers',
        'Wanderers',
        const Color(0xFF1565C0).toARGB32(),
        Colors.white.toARGB32(),
        null,
      ),
      (
        3,
        'Northview Rovers',
        'Rovers',
        const Color(0xFFC62828).toARGB32(),
        Colors.white.toARGB32(),
        null,
      ),
      (
        4,
        'Eastlake Athletic',
        'Athletic',
        const Color(0xFF6A1B9A).toARGB32(),
        Colors.white.toARGB32(),
        null,
      ),
      (
        5,
        'Central City SC',
        'City SC',
        const Color(0xFF00838F).toARGB32(),
        Colors.white.toARGB32(),
        null,
      ),
    ];

    for (final t in teams) {
      await _insertRow('Teams', '${t.$1}', {
        'id': t.$1,
        'fullName': t.$2,
        'shortName': t.$3,
        'color1': t.$4,
        'color2': t.$5,
        if (t.$6 != null) 'summary': t.$6,
        if (t.$1 == 1 && uid != null) 'createdBy': uid,
        if (t.$1 == 1 && uid != null) 'adminIds': [uid],
      });
    }

    await _insertRow('Seasons', '10', {
      'id': 10,
      'name': '2025-26 Varsity Season',
      'teamId': 1,
    });
    await _insertRow('Seasons', '9', {
      'id': 9,
      'name': '2024-25 Varsity Season',
      'teamId': 1,
    });

    final rosterSpecs = [
      (101, 'Mateo', 'Silva', 10),
      (102, 'Lucas', 'Bennett', 9),
      (103, 'Ethan', 'al-Mansoor', 7),
      (104, 'Noah', 'Kowalski', 8),
      (105, 'Liam', 'O\'Connor', 11),
      (106, 'Julian', 'Vance', 6),
      (107, 'Carlos', 'Mendez', 4),
      (108, 'Declan', 'Brooks', 5),
      (109, 'Owen', 'Hargreaves', 2),
      (110, 'Mason', 'Sterling', 3),
      (111, 'Jordan', 'Keller', 1), // Goalkeeper
    ];

    for (final seasonId in [10, 9]) {
      for (final spec in rosterSpecs) {
        final key = '${spec.$1}_$seasonId';
        await _insertRow('Players', key, {
          'id': spec.$1,
          'teamId': 1,
          'seasonId': seasonId,
          'teamId_seasonId': '1_$seasonId',
          'id_seasonId': '${spec.$1}_$seasonId',
          'firstName': spec.$2,
          'lastName': spec.$3,
          'number': spec.$4,
        });
      }
    }

    await _insertRow('TeamAccomplishments', '1', {
      'id': 1,
      'teamId': 1,
      'title': '2026 State Cup Champions',
      'description': 'Unbeaten 15-1-1 Season • Regional & State Title Winners',
      'year': 2026,
      'displayOrder': 0,
    });
    await _insertRow('TeamAccomplishments', '2', {
      'id': 2,
      'teamId': 1,
      'title': 'Fall Invitational Champions',
      'description': '4-0 Tournament Sweep • 14 Goals Scored, 2 Allowed',
      'year': 2025,
      'displayOrder': 1,
    });

    await _insertRow('TeamAwards', '1', {
      'id': 1,
      'teamId': 1,
      'seasonId': 10,
      'title': 'Premier Division Champions',
      'description': '1st Place Regular Season & Cup Winners',
    });

    await _insertRow('PlayerAwards', '1', {
      'id': 1,
      'playerId': 101,
      'seasonId': 10,
      'title': 'All-State Golden Boot & MVP',
      'description': '18 Goals • 11 Assists • 4 Match-Winners',
    });
    await _insertRow('PlayerAwards', '2', {
      'id': 2,
      'playerId': 111,
      'seasonId': 10,
      'title': 'Conference Goalkeeper of the Year',
      'description': '9 Clean Sheets • 84% Save Percentage',
    });

    // 5 completed matches + 1 live match + 1 upcoming match in Season 10, plus 1 completed in Season 9
    final gameSpecs = [
      (
        601,
        10,
        1,
        2,
        3,
        1,
        DateTime(2026, 10, 24, 19, 0),
        GameStatus.gameFinal,
        'State Cup Final',
      ),
      (
        602,
        10,
        3,
        1,
        1,
        2,
        DateTime(2026, 10, 17, 18, 30),
        GameStatus.gameFinal,
        'State Cup Semifinal',
      ),
      (
        603,
        10,
        1,
        4,
        4,
        0,
        DateTime(2026, 10, 10, 19, 0),
        GameStatus.gameFinal,
        'Conference Match',
      ),
      (
        604,
        10,
        5,
        1,
        2,
        2,
        DateTime(2026, 10, 3, 17, 0),
        GameStatus.gameFinal,
        'Conference Match',
      ),
      (
        605,
        10,
        1,
        2,
        2,
        1,
        DateTime(2026, 9, 26, 19, 0),
        GameStatus.gameFinalOT,
        'Overtime Derby',
      ),
      (
        606,
        10,
        1,
        3,
        1,
        1,
        DateTime(2026, 11, 27, 19, 30),
        GameStatus.secondHalf,
        'Live Exhibition Match',
      ),
      (
        607,
        10,
        4,
        1,
        0,
        0,
        DateTime(2026, 12, 5, 18, 0),
        GameStatus.notStarted,
        'Winter Showcase',
      ),
      (
        590,
        9,
        1,
        3,
        3,
        0,
        DateTime(2025, 10, 18, 19, 0),
        GameStatus.gameFinal,
        '2025 Regional Final',
      ),
    ];

    for (final g in gameSpecs) {
      await _insertRow('Games', '${g.$1}', {
        'id': g.$1,
        'seasonId': g.$2,
        'homeTeamId': g.$3,
        'awayTeamId': g.$4,
        'homeTeamScore': g.$5,
        'awayTeamScore': g.$6,
        'date': g.$7.toIso8601String(),
        'gameStatus': g.$8.index,
        'description': g.$9,
        'gameLinks': '',
        'isScrimmage': 0,
      });
    }

    int eventId = 2000;
    Future<int> addEvent({
      required int gameId,
      required int seasonId,
      required int teamId,
      int? playerId,
      required String type,
      required int data,
      required int period,
      required int minute,
    }) async {
      eventId++;
      await db.insert(
        'Events',
        {
          'id': eventId,
          'index': eventId,
          'gameId': gameId,
          'seasonId': seasonId,
          'teamId': teamId,
          'teamId_seasonId': '${teamId}_$seasonId',
          'playerId': playerId ?? -1,
          'eventType': type,
          'eventData': data,
          'eventPeriod': period,
          'eventMinute': minute,
          'eventUrls': '',
        },
        key: '$eventId',
      );
      return eventId;
    }

    // Match 601: Metro United FC 3 - 1 Westside Wanderers (State Cup Final)
    await addEvent(
        gameId: 601,
        seasonId: 10,
        teamId: 1,
        type: 'Period',
        data: 1,
        period: 1,
        minute: -1);
    final g1 = await addEvent(
        gameId: 601,
        seasonId: 10,
        teamId: 1,
        playerId: 101,
        type: 'Shot',
        data: ShotResult.goal.index,
        period: 1,
        minute: 14);
    await addEvent(
        gameId: 601,
        seasonId: 10,
        teamId: 1,
        playerId: 103,
        type: 'Assist',
        data: g1,
        period: 1,
        minute: 14);
    final s1 = await addEvent(
        gameId: 601,
        seasonId: 10,
        teamId: 2,
        type: 'Shot',
        data: ShotResult.onTargetSave.index,
        period: 1,
        minute: 22);
    await addEvent(
        gameId: 601,
        seasonId: 10,
        teamId: 1,
        playerId: 111,
        type: 'Save',
        data: s1,
        period: 1,
        minute: 22);
    await addEvent(
        gameId: 601,
        seasonId: 10,
        teamId: 1,
        playerId: 102,
        type: 'Shot',
        data: ShotResult.offTargetPost.index,
        period: 1,
        minute: 31);
    await addEvent(
        gameId: 601,
        seasonId: 10,
        teamId: 2,
        type: 'Shot',
        data: ShotResult.goal.index,
        period: 1,
        minute: 38);
    await addEvent(
        gameId: 601,
        seasonId: 10,
        teamId: 1,
        playerId: 104,
        type: 'Corner',
        data: 0,
        period: 1,
        minute: 41);

    // 2nd Half of Match 601
    await addEvent(
        gameId: 601,
        seasonId: 10,
        teamId: 1,
        type: 'Period',
        data: 3,
        period: 3,
        minute: -1);
    final g2 = await addEvent(
        gameId: 601,
        seasonId: 10,
        teamId: 1,
        playerId: 102,
        type: 'Shot',
        data: ShotResult.goal.index,
        period: 3,
        minute: 56);
    await addEvent(
        gameId: 601,
        seasonId: 10,
        teamId: 1,
        playerId: 101,
        type: 'Assist',
        data: g2,
        period: 3,
        minute: 56);
    await addEvent(
        gameId: 601,
        seasonId: 10,
        teamId: 1,
        playerId: 106,
        type: 'Foul',
        data: 0,
        period: 3,
        minute: 63);
    await addEvent(
        gameId: 601,
        seasonId: 10,
        teamId: 2,
        type: 'Card',
        data: 0,
        period: 3,
        minute: 68);
    await addEvent(
        gameId: 601,
        seasonId: 10,
        teamId: 1,
        playerId: 101,
        type: 'PenaltyKick',
        data: ShotResult.goal.index,
        period: 3,
        minute: 79);
    final s2 = await addEvent(
        gameId: 601,
        seasonId: 10,
        teamId: 2,
        type: 'Shot',
        data: ShotResult.onTargetSave.index,
        period: 3,
        minute: 85);
    await addEvent(
        gameId: 601,
        seasonId: 10,
        teamId: 1,
        playerId: 111,
        type: 'Save',
        data: s2,
        period: 3,
        minute: 85);

    // Match 602: Northview Rovers 1 - 2 Metro United FC
    final g602a = await addEvent(
        gameId: 602,
        seasonId: 10,
        teamId: 1,
        playerId: 103,
        type: 'Shot',
        data: ShotResult.goal.index,
        period: 1,
        minute: 19);
    await addEvent(
        gameId: 602,
        seasonId: 10,
        teamId: 1,
        playerId: 104,
        type: 'Assist',
        data: g602a,
        period: 1,
        minute: 19);
    await addEvent(
        gameId: 602,
        seasonId: 10,
        teamId: 3,
        type: 'Shot',
        data: ShotResult.goal.index,
        period: 3,
        minute: 52);
    final g602b = await addEvent(
        gameId: 602,
        seasonId: 10,
        teamId: 1,
        playerId: 101,
        type: 'Shot',
        data: ShotResult.goal.index,
        period: 3,
        minute: 74);
    await addEvent(
        gameId: 602,
        seasonId: 10,
        teamId: 1,
        playerId: 102,
        type: 'Assist',
        data: g602b,
        period: 3,
        minute: 74);
    final s602 = await addEvent(
        gameId: 602,
        seasonId: 10,
        teamId: 3,
        type: 'Shot',
        data: ShotResult.onTargetSave.index,
        period: 3,
        minute: 81);
    await addEvent(
        gameId: 602,
        seasonId: 10,
        teamId: 1,
        playerId: 111,
        type: 'Save',
        data: s602,
        period: 3,
        minute: 81);

    // Match 603: Metro United FC 4 - 0 Eastlake Athletic
    for (final (scorerId, assisterId, period, min) in [
      (101, 104, 1, 11),
      (102, 101, 1, 29),
      (105, 103, 3, 61),
      (103, 101, 3, 82),
    ]) {
      final gid = await addEvent(
          gameId: 603,
          seasonId: 10,
          teamId: 1,
          playerId: scorerId,
          type: 'Shot',
          data: ShotResult.goal.index,
          period: period,
          minute: min);
      await addEvent(
          gameId: 603,
          seasonId: 10,
          teamId: 1,
          playerId: assisterId,
          type: 'Assist',
          data: gid,
          period: period,
          minute: min);
    }

    // Match 604: Central City SC 2 - 2 Metro United FC
    await addEvent(
        gameId: 604,
        seasonId: 10,
        teamId: 5,
        type: 'Shot',
        data: ShotResult.goal.index,
        period: 1,
        minute: 15);
    await addEvent(
        gameId: 604,
        seasonId: 10,
        teamId: 1,
        playerId: 102,
        type: 'Shot',
        data: ShotResult.goal.index,
        period: 1,
        minute: 34);
    await addEvent(
        gameId: 604,
        seasonId: 10,
        teamId: 5,
        type: 'Shot',
        data: ShotResult.goal.index,
        period: 3,
        minute: 67);
    await addEvent(
        gameId: 604,
        seasonId: 10,
        teamId: 1,
        playerId: 104,
        type: 'Shot',
        data: ShotResult.goal.index,
        period: 3,
        minute: 88);

    // Match 605: Metro United FC 2 - 1 Westside Wanderers (OT)
    await addEvent(
        gameId: 605,
        seasonId: 10,
        teamId: 1,
        playerId: 101,
        type: 'Shot',
        data: ShotResult.goal.index,
        period: 1,
        minute: 27);
    await addEvent(
        gameId: 605,
        seasonId: 10,
        teamId: 2,
        type: 'Shot',
        data: ShotResult.goal.index,
        period: 3,
        minute: 71);
    await addEvent(
        gameId: 605,
        seasonId: 10,
        teamId: 1,
        playerId: 105,
        type: 'Shot',
        data: ShotResult.goal.index,
        period: 5,
        minute: 96);

    // Live Match 606: Metro United FC 1 - 1 Northview Rovers (2nd Half in progress)
    final g606 = await addEvent(
        gameId: 606,
        seasonId: 10,
        teamId: 1,
        playerId: 101,
        type: 'Shot',
        data: ShotResult.goal.index,
        period: 1,
        minute: 23);
    await addEvent(
        gameId: 606,
        seasonId: 10,
        teamId: 1,
        playerId: 103,
        type: 'Assist',
        data: g606,
        period: 1,
        minute: 23);
    await addEvent(
        gameId: 606,
        seasonId: 10,
        teamId: 3,
        type: 'Shot',
        data: ShotResult.goal.index,
        period: 3,
        minute: 54);
  }

  Future<void> _seedBasketballData() async {
    final db = DatabaseService.instance;
    final uid = FirebaseAuth.instance.currentUser?.uid;

    const orangeColor = Color(0xFFE65100);
    const navyColor = Color(0xFF1A237E);

    final teams = [
      (
        1,
        'Metro Hoops Elite',
        'Hoops Elite',
        orangeColor.toARGB32(),
        navyColor.toARGB32(),
        '3x Regional Champions • Varsity Boys Basketball',
      ),
      (
        2,
        'Westside Warriors',
        'Warriors',
        const Color(0xFF1565C0).toARGB32(),
        Colors.white.toARGB32(),
        null,
      ),
      (
        3,
        'Northview Knights',
        'Knights',
        const Color(0xFF2E7D32).toARGB32(),
        Colors.white.toARGB32(),
        null,
      ),
      (
        4,
        'Eastlake Eagles',
        'Eagles',
        const Color(0xFF6A1B9A).toARGB32(),
        Colors.white.toARGB32(),
        null,
      ),
      (
        5,
        'Central Titans',
        'Titans',
        const Color(0xFFC62828).toARGB32(),
        Colors.white.toARGB32(),
        null,
      ),
    ];

    for (final t in teams) {
      await _insertRow('Teams', '${t.$1}', {
        'id': t.$1,
        'fullName': t.$2,
        'shortName': t.$3,
        'color1': t.$4,
        'color2': t.$5,
        if (t.$6 != null) 'summary': t.$6,
        if (t.$1 == 1 && uid != null) 'createdBy': uid,
        if (t.$1 == 1 && uid != null) 'adminIds': [uid],
      });
    }

    await _insertRow('Seasons', '10', {
      'id': 10,
      'name': '2025-26 Varsity Season',
      'teamId': 1,
    });
    await _insertRow('Seasons', '9', {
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

    for (final seasonId in [10, 9]) {
      for (final spec in rosterSpecs) {
        final key = '${spec.$1}_$seasonId';
        await _insertRow('Players', key, {
          'id': spec.$1,
          'teamId': 1,
          'seasonId': seasonId,
          'teamId_seasonId': '1_$seasonId',
          'id_seasonId': '${spec.$1}_$seasonId',
          'firstName': spec.$2,
          'lastName': spec.$3,
          'number': spec.$4,
        });
      }
    }

    await _insertRow('TeamAccomplishments', '1', {
      'id': 1,
      'teamId': 1,
      'title': '2026 Regional Champions',
      'description': 'Undefeated 14-0 Conference Record & Regional Title',
      'year': 2026,
      'displayOrder': 0,
    });
    await _insertRow('TeamAccomplishments', '2', {
      'id': 2,
      'teamId': 1,
      'title': 'Holiday Classic Tournament 1st Place',
      'description': 'Averaged 76.4 PPG across 4 tournament games',
      'year': 2025,
      'displayOrder': 1,
    });

    await _insertRow('TeamAwards', '1', {
      'id': 1,
      'teamId': 1,
      'seasonId': 10,
      'title': 'District 4A Champions',
      'description': '1st Place Regular Season & Tournament',
    });

    await _insertRow('PlayerAwards', '1', {
      'id': 1,
      'playerId': 101,
      'seasonId': 10,
      'title': 'First-Team All-State MVP',
      'description': '24.8 PPG • 6.4 RPG • 5.8 APG • 42% 3PT',
    });
    await _insertRow('PlayerAwards', '2', {
      'id': 2,
      'playerId': 101,
      'seasonId': 10,
      'title': 'Regional Finals Player of the Game',
      'description': '32 PTS (6 3PM), 8 AST, 4 STL vs. Westside Warriors',
    });

    final gameSpecs = [
      (
        501,
        10,
        1,
        2,
        78,
        71,
        DateTime(2026, 2, 20, 19, 30),
        GameStatus.gameFinal,
        'Regional Finals',
      ),
      (
        502,
        10,
        3,
        1,
        62,
        74,
        DateTime(2026, 2, 14, 19, 0),
        GameStatus.gameFinal,
        'Regional Semifinal',
      ),
      (
        503,
        10,
        1,
        4,
        82,
        65,
        DateTime(2026, 2, 7, 19, 30),
        GameStatus.gameFinal,
        'Conference Game',
      ),
      (
        504,
        10,
        5,
        1,
        68,
        79,
        DateTime(2026, 1, 31, 18, 0),
        GameStatus.gameFinal,
        'Conference Game',
      ),
      (
        505,
        10,
        1,
        2,
        71,
        73,
        DateTime(2026, 1, 24, 19, 30),
        GameStatus.gameFinalOT,
        'Overtime Thriller',
      ),
      (
        506,
        10,
        1,
        3,
        38,
        34,
        DateTime(2026, 11, 27, 19, 30),
        GameStatus.secondHalf,
        'Live Showcase Game',
      ),
      (
        507,
        10,
        4,
        1,
        0,
        0,
        DateTime(2026, 12, 5, 19, 0),
        GameStatus.notStarted,
        'Winter Tip-Off',
      ),
      (
        401,
        9,
        1,
        3,
        69,
        58,
        DateTime(2025, 2, 15, 19, 0),
        GameStatus.gameFinal,
        '2025 Playoffs',
      ),
    ];

    for (final g in gameSpecs) {
      await _insertRow('Games', '${g.$1}', {
        'id': g.$1,
        'seasonId': g.$2,
        'homeTeamId': g.$3,
        'awayTeamId': g.$4,
        'homeTeamScore': g.$5,
        'awayTeamScore': g.$6,
        'date': g.$7.toIso8601String(),
        'gameStatus': g.$8.index,
        'description': g.$9,
        'gameLinks': '',
        'isScrimmage': 0,
      });
    }

    int eventId = 3000;
    Future<int> addEvent({
      required int gameId,
      required int seasonId,
      required int teamId,
      int? playerId,
      required String type,
      required int data,
      required int period,
      required int minute,
    }) async {
      eventId++;
      await db.insert(
        'Events',
        {
          'id': eventId,
          'index': eventId,
          'gameId': gameId,
          'seasonId': seasonId,
          'teamId': teamId,
          'teamId_seasonId': '${teamId}_$seasonId',
          'playerId': playerId ?? -1,
          'eventType': type,
          'eventData': data,
          'eventPeriod': period,
          'eventMinute': minute,
          'eventUrls': '',
        },
        key: '$eventId',
      );
      return eventId;
    }

    final playerIds = rosterSpecs.map((s) => s.$1).toList();

    // Quarter-by-quarter events for Game 501 (78 - 71 vs Westside Warriors)
    final qScores = [
      (1, 3, 5, 1, 2, 5, 2), // Q1: 20 - 18
      (3, 2, 6, 3, 3, 3, 2), // Q2: 21 - 17
      (5, 3, 4, 1, 2, 5, 3), // Q3: 18 - 19
      (7, 2, 5, 3, 1, 6, 2), // Q4: 19 - 17 => Total 78 - 71
    ];

    int minuteCounter = 1;
    for (final q in qScores) {
      final period = q.$1;
      for (int i = 0; i < q.$2; i++) {
        final shooterId = playerIds[i % 4];
        final assisterId = playerIds[(i + 1) % 5];
        final ptId = await addEvent(
          gameId: 501,
          seasonId: 10,
          teamId: 1,
          playerId: shooterId,
          type: 'Point',
          data: 3,
          period: period,
          minute: minuteCounter++,
        );
        await addEvent(
          gameId: 501,
          seasonId: 10,
          teamId: 1,
          playerId: assisterId,
          type: 'Assist',
          data: ptId,
          period: period,
          minute: minuteCounter,
        );
      }
      for (int i = 0; i < q.$3; i++) {
        final shooterId = playerIds[(i + 1) % 6];
        await addEvent(
          gameId: 501,
          seasonId: 10,
          teamId: 1,
          playerId: shooterId,
          type: 'Point',
          data: 2,
          period: period,
          minute: minuteCounter++,
        );
      }
      for (int i = 0; i < q.$4; i++) {
        final shooterId = playerIds[i % 3];
        await addEvent(
          gameId: 501,
          seasonId: 10,
          teamId: 1,
          playerId: shooterId,
          type: 'Point',
          data: 1,
          period: period,
          minute: minuteCounter++,
        );
      }
      for (int i = 0; i < q.$5; i++) {
        await addEvent(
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
        await addEvent(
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
        await addEvent(
          gameId: 501,
          seasonId: 10,
          teamId: 2,
          type: 'Point',
          data: 1,
          period: period,
          minute: minuteCounter++,
        );
      }
      await addEvent(
        gameId: 501,
        seasonId: 10,
        teamId: 1,
        playerId: playerIds[0],
        type: 'Miss',
        data: 3,
        period: period,
        minute: minuteCounter++,
      );
      await addEvent(
        gameId: 501,
        seasonId: 10,
        teamId: 1,
        playerId: playerIds[2],
        type: 'Rebound',
        data: 3,
        period: period,
        minute: minuteCounter++,
      );
      await addEvent(
        gameId: 501,
        seasonId: 10,
        teamId: 1,
        playerId: playerIds[0],
        type: 'Steal',
        data: 0,
        period: period,
        minute: minuteCounter++,
      );
      await addEvent(
        gameId: 501,
        seasonId: 10,
        teamId: 1,
        playerId: playerIds[2],
        type: 'Block',
        data: 0,
        period: period,
        minute: minuteCounter++,
      );
    }

    // Live Game 506 (2nd Quarter in progress: 38 - 34)
    for (final (teamId, playerId, pts, period) in [
      (1, 101, 3, 1),
      (1, 102, 2, 1),
      (2, null, 3, 1),
      (1, 101, 3, 3),
      (1, 103, 2, 3),
      (2, null, 2, 3),
    ]) {
      await addEvent(
        gameId: 506,
        seasonId: 10,
        teamId: teamId,
        playerId: playerId,
        type: 'Point',
        data: pts,
        period: period,
        minute: -1,
      );
    }
  }
}
