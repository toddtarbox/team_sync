import 'package:team_sync/features/seasons/models/season.dart';
import 'package:team_sync/features/teams/models/team_accomplishment.dart';
import 'package:team_sync/core/services/database_service.dart';

/// Award or recognition for a team (e.g., Tournament Winner, Championship)
class TeamAward {
  final int id;
  final int teamId;
  final int seasonId;
  final String title;
  final String? description;
  final String? imageUrl;
  final String? url;
  final bool isPromoted;

  TeamAward({
    required this.id,
    required this.teamId,
    required this.seasonId,
    required this.title,
    this.description,
    this.imageUrl,
    this.url,
    this.isPromoted = false,
  });

  factory TeamAward.fromMap(Map<String, dynamic> map) {
    return TeamAward(
      id: map['id'] as int,
      teamId: map['teamId'] as int,
      seasonId: map['seasonId'] as int,
      title: map['title'] as String,
      description: map['description'] as String?,
      imageUrl: map['imageUrl'] as String?,
      url: map['url'] as String?,
      isPromoted: (map['isPromoted'] as bool?) ?? false,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'teamId': teamId,
      'seasonId': seasonId,
      'title': title,
      'description': description,
      'imageUrl': imageUrl,
      'url': url,
      'isPromoted': isPromoted,
    };
  }

  TeamAward copyWith({
    int? id,
    int? teamId,
    int? seasonId,
    String? title,
    String? description,
    String? imageUrl,
    String? url,
    bool? isPromoted,
  }) {
    return TeamAward(
      id: id ?? this.id,
      teamId: teamId ?? this.teamId,
      seasonId: seasonId ?? this.seasonId,
      title: title ?? this.title,
      description: description ?? this.description,
      imageUrl: imageUrl ?? this.imageUrl,
      url: url ?? this.url,
      isPromoted: isPromoted ?? this.isPromoted,
    );
  }

  static Future<List<TeamAward>> listFromSeasonId(int seasonId) async {
    final results = await DatabaseService.instance
        .query('TeamAwards', orderByChild: 'seasonId', equalTo: seasonId);
    final awards = results.map((a) => TeamAward.fromMap(a)).toList();

    // Sort by title
    awards.sort((a, b) => a.title.compareTo(b.title));

    return awards;
  }

  static Future<List<TeamAward>> listFromTeamId(int teamId) async {
    final results = await DatabaseService.instance
        .query('TeamAwards', orderByChild: 'teamId', equalTo: teamId);
    final awards = results.map((a) => TeamAward.fromMap(a)).toList();

    // Sort by season ID (most recent first), then by title
    awards.sort((a, b) {
      final seasonCompare = b.seasonId.compareTo(a.seasonId);
      if (seasonCompare != 0) return seasonCompare;
      return a.title.compareTo(b.title);
    });

    return awards;
  }

  /// Helper to get season name for display
  Future<String> getSeasonName() async {
    try {
      final seasonResults = await DatabaseService.instance
          .query('Seasons', orderByChild: 'id', equalTo: seasonId);
      if (seasonResults.isNotEmpty) {
        final season = Season.fromMap(seasonResults.first);
        return season.name;
      }
    } catch (e) {
      // Season not found
    }
    return 'Season $seasonId';
  }

  Future<void> save() async {
    await DatabaseService.instance.insert(
      'TeamAwards',
      toMap(),
      key: id.toString(),
    );
  }

  Future<void> delete() async {
    await DatabaseService.instance.delete(
      'TeamAwards',
      key: id.toString(),
    );
  }

  /// Promote this season award to a team-wide accomplishment
  /// Returns the created TeamAccomplishment
  Future<TeamAccomplishment> promoteToAccomplishment(
      {int? displayOrder}) async {
    // Get season info to extract the year
    final seasonName = await getSeasonName();
    int? year;

    // Try to extract year from season name (e.g., "2023 Season" -> 2023)
    final yearMatch = RegExp(r'(\d{4})').firstMatch(seasonName);
    if (yearMatch != null) {
      year = int.tryParse(yearMatch.group(1)!);
    }

    // Create accomplishment with a new ID to avoid conflicts
    final accomplishment = TeamAccomplishment(
      id: DateTime.now().millisecondsSinceEpoch,
      teamId: teamId,
      title: title,
      description: description != null && description!.isNotEmpty
          ? '$description ($seasonName)'
          : seasonName,
      imageUrl: imageUrl,
      url: url,
      year: year,
      displayOrder: displayOrder ?? 0,
    );

    await accomplishment.save();
    return accomplishment;
  }
}
