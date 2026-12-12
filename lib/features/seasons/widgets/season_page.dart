import 'dart:async';
import 'package:universal_io/io.dart';

import 'package:carousel_slider/carousel_slider.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:photo_view/photo_view.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:team_sync/l10n/app_localizations.dart';
import 'package:team_sync/features/games/models/game.dart';
import 'package:team_sync/features/players/models/player.dart';
import 'package:team_sync/features/players/models/player_award.dart';
import 'package:team_sync/features/seasons/models/season.dart';
import 'package:team_sync/features/teams/models/team_award.dart';
import 'package:team_sync/features/data_import/services/bound_game_stats_importer_service.dart';
import 'package:team_sync/features/data_import/services/data_importer_service.dart';
import 'package:team_sync/core/services/database_service.dart';
import 'package:team_sync/features/sports/services/sport_strategy.dart';
import 'package:team_sync/core/utils/navigation_helper.dart';
import 'package:team_sync/core/widgets/breadcrumbs.dart';
import 'package:team_sync/core/widgets/common/award_card.dart';
import 'package:team_sync/core/widgets/common/award_detail_dialog.dart';
import 'package:team_sync/core/widgets/common/tappable_image.dart';
import 'package:team_sync/features/games/widgets/game_editor.dart';
import 'package:team_sync/features/games/widgets/game_result.dart';
import 'package:team_sync/core/widgets/responsive_avatar.dart';
import 'package:team_sync/features/games/widgets/scoring_summary.dart';
import 'package:team_sync/features/seasons/widgets/season_calendar_view.dart';
import 'package:team_sync/features/seasons/widgets/season_record.dart';
import 'package:team_sync/core/widgets/standard_appbar.dart';
import 'package:team_sync/core/widgets/video_thumbnail.dart';
import 'package:url_launcher/url_launcher.dart';

enum SeasonViewType { list, calendar }

class SeasonPage extends StatefulWidget {
  final Season season;
  final SeasonViewType initialViewType;

  const SeasonPage({
    super.key,
    required this.season,
    this.initialViewType = SeasonViewType.list,
  });

  @override
  State<SeasonPage> createState() => _SeasonPageState();
}

class _SeasonPageState extends State<SeasonPage> {
  final format = DateFormat('E MMM dd, yyyy');
  final saveFormat = DateFormat('MM.dd.yyyy');
  int _expandedGameId = 0;
  Future<Season>? _seasonFuture;
  Timer? _seasonLoadTimer;
  bool _seasonLoadTimedOut = false;

  // New: controllers for awards carousel on web
  final CarouselSliderController _teamAwardsController =
      CarouselSliderController();
  final CarouselSliderController _playerAwardsController =
      CarouselSliderController();
  bool _awardsExpanded = false; // Default to collapsed
  int _teamCurrentPage = 0;
  int _playerCurrentPage = 0;

  // Bulk Import State
  bool _isBulkImporting = false;
  String _bulkImportStatus = '';
  final _statsImporter = BoundGameStatsImporterService();
  final _dataImporter = DataImporterService();

  // Cache the awards future to prevent rebuilding on setState
  final Map<int, Future<List<dynamic>>> _awardsFutureCache = {};

  late Set<SeasonViewType> _viewType;

  // Helper to get path segments that works with hash-based routing used by go_router on web.
  List<String> _getPathSegments() {
    final uri = Uri.base;
    if (uri.fragment.isNotEmpty) {
      // Fragment may contain a path like '/team/123/season/45'
      try {
        final fragUri = Uri.parse(uri.fragment);
        if (fragUri.pathSegments.isNotEmpty) {
          return fragUri.pathSegments;
        }
      } catch (e) {
        // ignore and fall back to pathSegments
      }
    }
    return uri.pathSegments;
  }

  @override
  void initState() {
    super.initState();
    _viewType = {widget.initialViewType};
    _loadAwardsExpansionState();
  }

  Future<void> _loadAwardsExpansionState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final expanded =
          prefs.getBool('awards_expanded') ?? false; // Default false
      if (mounted) {
        setState(() {
          _awardsExpanded = expanded;
        });
      }
    } catch (e) {
      // Silently fail
    }
  }

  Future<void> _saveAwardsExpansionState(bool expanded) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('awards_expanded', expanded);
    } catch (e) {
      // Silently fail
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Initialize the season future once so FutureBuilder doesn't restart it
    _seasonFuture ??= widget.season.load().then((_) => widget.season);
  }

  void _startSeasonLoad() {
    _seasonLoadTimedOut = false;
    _seasonFuture = _loadSeason(context).timeout(const Duration(seconds: 20),
        onTimeout: () => throw Exception('Season load timed out'));

    // Start a short UI-only timer to show retry after 12s
    _seasonLoadTimer?.cancel();
    _seasonLoadTimer = Timer(const Duration(seconds: 12), () {
      if (mounted) {
        setState(() {
          _seasonLoadTimedOut = true;
        });
      }
    });

    // When the future completes, cancel the timer and clear timeout flag
    _seasonFuture!.then((_) {
      _seasonLoadTimer?.cancel();
      if (mounted) setState(() => _seasonLoadTimedOut = false);
    }).catchError((_) {
      _seasonLoadTimer?.cancel();
    });
  }

  void _retrySeasonLoad() {
    setState(() {
      _seasonLoadTimedOut = false;
      _startSeasonLoad();
    });
  }

  String _getDatabaseId(BuildContext context) {
    return DatabaseService.instance.publicShareId!;
  }

  @override
  Widget build(BuildContext context) {
    // Resolve the season using FutureBuilder so deep links without a provided
    // Season object render correctly. The entire scaffold depends on the
    // resolved season, so construct it inside the FutureBuilder.
    return FutureBuilder<Season>(
      future: _seasonFuture,
      builder: (BuildContext context, AsyncSnapshot<Season> snapshot) {
        if (snapshot.hasData && snapshot.data != null) {
          final season = snapshot.data!;
          final games = season.games;

          if (games.isEmpty) {
            // Show scaffold with app bar so deep-linked pages still show the header
            return Scaffold(
              appBar: buildStandardAppBar(
                  context: context,
                  team: season.team,
                  title: Text(season.name,
                      style: const TextStyle(
                          fontSize: 24, fontWeight: FontWeight.bold)),
                  actions: [
                    // Edit season name button for mobile admins
                    if (!kIsWeb &&
                        season.team.isTeamAdmin(
                            FirebaseAuth.instance.currentUser?.uid))
                      IconButton(
                        onPressed: () => _showEditSeasonNameDialog(season),
                        icon: const Icon(Icons.edit),
                        tooltip: 'Edit season name',
                      ),
                    IconButton(
                        onPressed: () {
                          final databaseId = _getDatabaseId(context);
                          NavigationHelper.navigateTo(context,
                              '/team/$databaseId/season/${season.id}/players');
                        },
                        icon: const Icon(Icons.person_sharp)),
                    IconButton(
                        onPressed: () {
                          final databaseId = _getDatabaseId(context);
                          NavigationHelper.navigateTo(context,
                              '/team/$databaseId/season/${season.id}/stats');
                        },
                        icon: const Icon(Icons.analytics)),
                    PopupMenuButton<String>(
                      onSelected: (value) async {
                        if (value == 'import_season_stats') {
                          await _importMissingStats(season);
                        }
                      },
                      itemBuilder: (BuildContext context) {
                        return [
                          const PopupMenuItem<String>(
                            value: 'import_season_stats',
                            child: Text('Import Missing Stats'),
                          ),
                        ];
                      },
                    ),
                  ]),
              floatingActionButton: kIsWeb
                  ? null
                  : Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [season.team.color1, season.team.color2],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        shape: BoxShape.circle,
                      ),
                      child: FloatingActionButton(
                          backgroundColor: Colors.transparent,
                          elevation: 0,
                          child: const Icon(Icons.add),
                          onPressed: () {
                            _showGame(season: season);
                          })),
              body: Column(
                children: [
                  Center(
                      child: Breadcrumbs(
                    items: buildTeamBreadcrumbs(
                      databaseId: DatabaseService.instance.publicShareId ?? '',
                      teamName: season.team.fullName,
                      seasonName: season.name,
                      seasonId: season.id,
                    ),
                  )),
                  if (season.logoUrl != null && season.logoUrl!.isNotEmpty)
                    GestureDetector(
                      onTap: () {
                        _showPhoto(context, season.logoUrl);
                      },
                      onDoubleTap: !kIsWeb &&
                              season.team.isTeamAdmin(
                                  FirebaseAuth.instance.currentUser?.uid)
                          ? () => _showEditSeasonNameDialog(season)
                          : null,
                      child: Container(
                        height: 200,
                        margin: const EdgeInsets.symmetric(horizontal: 16),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          image: DecorationImage(
                            image: NetworkImage(season.logoUrl!),
                            fit: BoxFit.cover,
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                      ),
                    ),
                  Expanded(
                    child: Center(
                        child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                          Text(AppLocalizations.of(context)!.noGamesFound,
                              style: const TextStyle(fontSize: 24)),
                          GestureDetector(
                              onTap: () {
                                _showGame(season: season);
                              },
                              child: Text(
                                  AppLocalizations.of(context)!
                                      .createNewGameToStart,
                                  style: const TextStyle(
                                      fontSize: 18, color: Colors.blue))),
                        ])),
                  ),
                ],
              ),
            );
          }

          return Scaffold(
              appBar: buildStandardAppBar(
                  context: context,
                  team: season.team,
                  title: Text(season.name,
                      style: const TextStyle(
                          fontSize: 24, fontWeight: FontWeight.bold)),
                  actions: [
                    // Edit season name button for mobile admins
                    if (!kIsWeb &&
                        season.team.isTeamAdmin(
                            FirebaseAuth.instance.currentUser?.uid))
                      IconButton(
                        onPressed: () => _showEditSeasonNameDialog(season),
                        icon: const Icon(Icons.edit),
                        tooltip: 'Edit season name',
                      ),
                    IconButton(
                        onPressed: () {
                          final databaseId = _getDatabaseId(context);
                          NavigationHelper.navigateTo(context,
                              '/team/$databaseId/season/${season.id}/players');
                        },
                        icon: const Icon(Icons.person_sharp)),
                    IconButton(
                        onPressed: () {
                          final databaseId = _getDatabaseId(context);
                          NavigationHelper.navigateTo(context,
                              '/team/$databaseId/season/${season.id}/stats');
                        },
                        icon: const Icon(Icons.analytics)),
                  ]),
              floatingActionButton: kIsWeb
                  ? null
                  : Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [season.team.color1, season.team.color2],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        shape: BoxShape.circle,
                      ),
                      child: FloatingActionButton(
                          backgroundColor: Colors.transparent,
                          elevation: 0,
                          child: const Icon(Icons.add),
                          onPressed: () {
                            _showGame(season: season);
                          })),
              body: Column(
                children: [
                  // Fixed header section - image, and record
                  Center(
                    child: Column(
                      children: [
                        Breadcrumbs(
                          items: buildTeamBreadcrumbs(
                            databaseId:
                                DatabaseService.instance.publicShareId ?? '',
                            teamName: season.team.fullName,
                            seasonName: season.name,
                            seasonId: season.id,
                          ),
                        ),
                        season.logoUrl != null && season.logoUrl!.isNotEmpty
                            ? GestureDetector(
                                onTap: () {
                                  _showPhoto(context, season.logoUrl);
                                },
                                onDoubleTap: !kIsWeb &&
                                        season.team.isTeamAdmin(FirebaseAuth
                                            .instance.currentUser?.uid)
                                    ? () => _showEditSeasonNameDialog(season)
                                    : null,
                                child: Container(
                                  height: 200,
                                  margin: const EdgeInsets.symmetric(
                                      horizontal: 16),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(16),
                                    image: DecorationImage(
                                      image: NetworkImage(season.logoUrl!),
                                      fit: BoxFit.cover,
                                    ),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: Stack(
                                    children: [
                                      Container(
                                        decoration: BoxDecoration(
                                          gradient: LinearGradient(
                                            begin: Alignment.topCenter,
                                            end: Alignment.bottomCenter,
                                            colors: [
                                              Colors.transparent,
                                              Colors.black
                                                  .withValues(alpha: 0.7),
                                            ],
                                            stops: const [0.5, 1.0],
                                          ),
                                        ),
                                      ),
                                      Positioned(
                                        bottom: 0,
                                        left: 0,
                                        right: 0,
                                        child: Padding(
                                          padding: const EdgeInsets.all(10),
                                          child: Center(
                                              child: SeasonRecord(
                                            [season],
                                            isCompact: true,
                                          )),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            : Container(
                                decoration: const BoxDecoration(
                                  borderRadius: BorderRadius.only(
                                    bottomLeft: Radius.circular(25),
                                    bottomRight: Radius.circular(25),
                                  ),
                                ),
                                child: Container(
                                  color: Colors.transparent,
                                  child: Padding(
                                    padding: const EdgeInsets.all(10),
                                    child:
                                        Center(child: SeasonRecord([season])),
                                  ),
                                ),
                              ),
                      ],
                    ),
                  ),

                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8.0),
                    child: SegmentedButton<SeasonViewType>(
                      segments: const [
                        ButtonSegment(
                            value: SeasonViewType.list,
                            label: Text('List'),
                            icon: Icon(Icons.list)),
                        ButtonSegment(
                            value: SeasonViewType.calendar,
                            label: Text('Calendar'),
                            icon: Icon(Icons.calendar_month)),
                      ],
                      selected: _viewType,
                      onSelectionChanged: (Set<SeasonViewType> newSelection) {
                        setState(() {
                          _viewType = newSelection;
                        });
                      },
                    ),
                  ),
                  // Scrollable content section
                  if (_viewType.contains(SeasonViewType.calendar))
                    Expanded(
                      child: SeasonCalendarView(
                          season: season,
                          games: games,
                          onGameTap: (game) {
                            if (!kIsWeb) {
                              _showGameOptions(game, season);
                            } else {
                              _goToGame(game, season);
                            }
                          }),
                    )
                  else
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.all(10),
                        children: [
                          Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 1400),
                              child: Column(
                                children: [
                                  // Awards Section
                                  _buildAwardsSection(season),
                                  // Games list
                                  ...games.map((game) {
                                    final opponent =
                                        game.isHomeTeam(season.teamId)
                                            ? game.awayTeam
                                            : game.homeTeam;
                                    final hasLogo = opponent.logoUrl != null &&
                                        opponent.logoUrl!.isNotEmpty;

                                    final videoLink = game
                                                .gameLinks?.isNotEmpty ??
                                            false
                                        ? GestureDetector(
                                            onTap: () async {
                                              await _launchUrl(game.gameLinks!);
                                            },
                                            child: VideoThumbnail(
                                                game.gameLinks!,
                                                width: 40,
                                                height: 28),
                                          )
                                        : const SizedBox(width: 24);

                                    final linkWidget = Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (hasLogo)
                                          Padding(
                                            padding: const EdgeInsets.only(
                                                right: 8.0),
                                            child: SizedBox(
                                              width: 32,
                                              height: 32,
                                              child: ResponsiveAvatar(
                                                imageUrl: opponent.logoUrl,
                                                initials: opponent
                                                        .shortName.isNotEmpty
                                                    ? opponent.shortName[0]
                                                    : '?',
                                                backgroundColor: opponent.color1
                                                    .withOpacity(0.2),
                                              ),
                                            ),
                                          ),
                                        videoLink,
                                      ],
                                    );

                                    final gameCard = Container(
                                      padding: const EdgeInsets.all(5),
                                      child: Stack(
                                        children: [
                                          Card(
                                            child: Column(
                                              children: [
                                                ListTile(
                                                  title: Text(
                                                      game.displayName(
                                                          season.teamId),
                                                      style: const TextStyle(
                                                          fontWeight:
                                                              FontWeight.bold)),
                                                  subtitle: Text(
                                                    game.date.hour == 0 &&
                                                            game.date.minute ==
                                                                0
                                                        ? format
                                                            .format(game.date)
                                                        : '${format.format(game.date)} at ${_formatTime12Hour(game.date)}',
                                                  ),
                                                  leading: linkWidget,
                                                  trailing: Container(
                                                    margin:
                                                        const EdgeInsets.only(
                                                            top: 20),
                                                    child: IconButton(
                                                      icon: Icon(game.id ==
                                                              _expandedGameId
                                                          ? Icons.expand_less
                                                          : Icons.expand_more),
                                                      onPressed: () async {
                                                        setState(() {
                                                          _expandedGameId = game
                                                                      .id ==
                                                                  _expandedGameId
                                                              ? 0
                                                              : game.id;
                                                        });
                                                      },
                                                    ),
                                                  ),
                                                  onTap: () {
                                                    if (!kIsWeb) {
                                                      _showGameOptions(
                                                          game, season);
                                                    } else {
                                                      _goToGame(game, season);
                                                    }
                                                  },
                                                ),
                                                if (game.id == _expandedGameId)
                                                  ScoringSummary(season,
                                                      season.team, game),
                                              ],
                                            ),
                                          ),
                                          Positioned(
                                            top: 0,
                                            right: 0,
                                            child:
                                                GameResult(game, season.teamId),
                                          ),
                                        ],
                                      ),
                                    );

                                    if (kIsWeb) return gameCard;

                                    return Dismissible(
                                      key: Key(game.id.toString()),
                                      direction: DismissDirection.startToEnd,
                                      dismissThresholds: const {
                                        DismissDirection.startToEnd: 0.5,
                                      },
                                      background: Container(color: Colors.red),
                                      confirmDismiss: (_) {
                                        return showDialog<bool>(
                                          context: context,
                                          builder: (BuildContext context) {
                                            return AlertDialog(
                                              title: Text(
                                                  AppLocalizations.of(context)!
                                                      .confirmDelete),
                                              content: Text(AppLocalizations.of(
                                                      context)!
                                                  .areYouSureYouWantToDeleteThisGame),
                                              actions: [
                                                TextButton(
                                                  child: Text(
                                                      AppLocalizations.of(
                                                              context)!
                                                          .continueButton),
                                                  onPressed: () {
                                                    Navigator.pop(
                                                        context, true);
                                                  },
                                                ),
                                                TextButton(
                                                  child: Text(
                                                      AppLocalizations.of(
                                                              context)!
                                                          .cancelButton),
                                                  onPressed: () {
                                                    Navigator.pop(
                                                        context, false);
                                                  },
                                                ),
                                              ],
                                            );
                                          },
                                        );
                                      },
                                      onDismissed: (direction) async {
                                        final candidates = await DatabaseService
                                            .instance
                                            .query('Games',
                                                orderByChild: 'id',
                                                equalTo: game.id);
                                        for (final c in candidates) {
                                          final k = c['_key']?.toString();
                                          if (k != null) {
                                            await DatabaseService.instance
                                                .delete('Games', key: k);
                                          }
                                        }
                                        setState(() {});
                                      },
                                      child: gameCard,
                                    );
                                  }),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ));
        } else if (snapshot.hasError) {
          // Show detailed error in debug mode so it's visible when deep-linking fails.
          return Scaffold(
            appBar: AppBar(title: const Text('Error')),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.error_outline,
                          size: 48, color: Colors.red),
                      const SizedBox(height: 12),
                      Text('Error loading season:'),
                      const SizedBox(height: 8),
                      Text(snapshot.error.toString(),
                          textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      ElevatedButton(
                          onPressed: _retrySeasonLoad,
                          child: const Text('Retry'))
                    ],
                  ),
                ),
              ),
            ),
          );
        } else {
          // Still waiting: show spinner normally, but if we've timed out, show retry UI
          if (_seasonLoadTimedOut) {
            return Center(
                child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.error_outline, size: 48, color: Colors.red),
                const SizedBox(height: 12),
                Text('Taking too long to load season.'),
                const SizedBox(height: 8),
                ElevatedButton(
                    onPressed: _retrySeasonLoad, child: const Text('Retry'))
              ],
            ));
          }
          return _buildSeasonSkeleton(context);
        }
      },
    );
  }

  @override
  void dispose() {
    _seasonLoadTimer?.cancel();
    // CarouselSlider controllers don't need disposal
    super.dispose();
  }

  Future<void> _launchUrl(String url) async {
    final urls = url.split(',');
    if (urls.length == 1) {
      await launchUrl(Uri.parse(url));
    } else {
      await showDialog(
          context: context,
          builder: (context) {
            return AlertDialog(
              title: const Text("Which Link"),
              content: DropdownMenu(
                  dropdownMenuEntries: urls
                      .map((url) =>
                          DropdownMenuEntry<String>(value: url, label: url))
                      .toList(growable: false),
                  onSelected: (url) {
                    _launchUrl(url!);
                  }),
              actions: [
                TextButton(
                  child: const Text("Cancel"),
                  onPressed: () {
                    Navigator.pop(context, false);
                  },
                ),
              ],
            );
          });
    }
  }

  String? _getBoundUrl(Game game) {
    final linksStr = game.gameLinks;
    if (linksStr == null || linksStr.isEmpty) return null;
    final links = linksStr.split(',');
    for (final link in links) {
      if (link.contains('gobound.com') || link.contains('quikstatsiowa.com')) {
        return link.trim();
      }
    }
    return null;
  }

  Future<void> _importMissingStats(Season season) async {
    if (_isBulkImporting) return;

    if (!kIsWeb &&
        !season.team.isTeamAdmin(FirebaseAuth.instance.currentUser?.uid)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Only admins can import stats.')),
        );
      }
      return;
    }

    setState(() {
      _isBulkImporting = true;
      _bulkImportStatus = 'Analyzing games...';
    });

    showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) {
          return const AlertDialog(
            title: Text('Importing Stats'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                LinearProgressIndicator(),
                SizedBox(height: 16),
                Text('Processing missing stats...'),
              ],
            ),
          );
        });

    int success = 0;
    int skipped = 0;
    int failed = 0;

    try {
      final gamesToProcess = season.games
          .where((g) => g.isCompleted && (_getBoundUrl(g) != null))
          .toList();

      for (var i = 0; i < gamesToProcess.length; i++) {
        final game = gamesToProcess[i];
        final url = _getBoundUrl(game);

        if (url == null) continue;

        setState(() {
          _bulkImportStatus =
              'Processing ${i + 1}/${gamesToProcess.length}: ${game.displayName(season.teamId)}';
        });

        try {
          // Check if ANY events exist for this game to avoid duplication
          final existingEvents = await DatabaseService.instance
              .query('GameEvents', orderByChild: 'gameId', equalTo: game.id);

          if (existingEvents.isNotEmpty) {
            skipped++;
            continue;
          }

          final statsRows = await _statsImporter.parseGameStats(
            url: url,
            gameId: game.id,
            teamId: season.teamId,
            seasonId: season.id,
          );

          if (statsRows.isNotEmpty) {
            await _dataImporter.importData(
              rows: statsRows,
              fileName: 'Auto Import ${game.id}',
              entityType: 'GameEvent',
            );
            success++;
          } else {
            skipped++;
          }
        } catch (e) {
          failed++;
          debugPrint('Failed to import game ${game.id}: $e');
        }
      }
    } catch (e) {
      debugPrint('Bulk import error: $e');
    } finally {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        setState(() {
          _isBulkImporting = false;
          _bulkImportStatus = '';
        });

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(
                  'Import Complete: $success imported, $skipped skipped, $failed failed.')),
        );
      }
    }
  }

  Future<Season> _loadSeason(BuildContext context) async {
    // If season was provided, just load it
    await widget.season.load();
    return widget.season;
  
    // Try to extract seasonId from the current URL path (e.g. /team/:db/season/:seasonId)
    try {
      // Ensure the database is opened for the shared database id in the URL
      try {
        final segmentsForDb = _getPathSegments();
        final teamIndex = segmentsForDb.indexOf('team');
        if (teamIndex != -1 && teamIndex + 1 < segmentsForDb.length) {
          final dbId = segmentsForDb[teamIndex + 1];
          if (DatabaseService.instance.publicShareId == null ||
              DatabaseService.instance.publicShareId != dbId) {
            // try opening the shared DB but don't block forever
            try {
              final opened = await DatabaseService.instance
                  .openFromId(dbId)
                  .timeout(const Duration(seconds: 10));
              if (!opened) {
                throw Exception('Failed to open shared database: $dbId');
              }
            } catch (te) {
              rethrow;
            }
          }
        }
      } catch (e) {
        rethrow;
      }
      final segments = _getPathSegments();
      final seasonIndex = segments.indexOf('season');
      if (seasonIndex == -1 || seasonIndex + 1 >= segments.length) {
        throw Exception('Season id not found in URL');
      }

      final seasonIdString = segments[seasonIndex + 1];
      final seasonId = int.parse(seasonIdString);

      List<Map<String, dynamic>> results;
      try {
        results = await DatabaseService.instance
            .query('Seasons', orderByChild: 'id', equalTo: seasonId)
            .timeout(const Duration(seconds: 10));
      } catch (te) {
        rethrow;
      }

      if (results.isEmpty) {
        throw Exception('Season not found: $seasonId');
      }

      final season = Season.fromMap(results.first);
      await season.load();
      return season;
    } catch (e) {
      rethrow;
    }
  }

  void _showGame({Game? game, Season? season}) {
    showDialog(
      context: context,
      builder: (context) {
        return Dialog(
          backgroundColor: Theme.of(context).colorScheme.surface,
          surfaceTintColor: Theme.of(context).colorScheme.surface,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: GameEditor(
            season: season ?? widget.season,
            game: game,
          ),
        );
      },
    ).then((_) async {
      // Reload to ensure we see any updates/additions
      await _loadSeason(context);
      if (mounted) setState(() {});
    });
  }

  Widget _buildAwardsSection(Season season) {
    final loc = AppLocalizations.of(context)!;

    // Cache the future so it doesn't rebuild when setState is called
    _awardsFutureCache[season.id] ??= Future.wait([
      _loadPlayerAwards(season.id),
      _loadTeamAwards(season.id),
    ]);

    return FutureBuilder<List<dynamic>>(
      future: _awardsFutureCache[season.id],
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return _buildAwardsSectionSkeleton();
        }

        if (snapshot.hasError) {
          return Padding(
            padding: const EdgeInsets.all(16.0),
            child: Text(
              'Error loading awards: ${snapshot.error}',
              style: const TextStyle(color: Colors.red),
            ),
          );
        }

        final playerAwards =
            (snapshot.data?[0] as List<Map<String, dynamic>>?) ?? [];
        final teamAwards = (snapshot.data?[1] as List<TeamAward>?) ?? [];

        // On mobile, always show the section (even if empty) so coaches can add awards
        // On web, hide if empty
        if (kIsWeb && playerAwards.isEmpty && teamAwards.isEmpty) {
          return const SizedBox.shrink();
        }

        return Card(
          margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          elevation: 4,
          child: ExpansionTile(
            initiallyExpanded: _awardsExpanded,
            // Auto-play is handled by CarouselSlider based on _awardsExpanded state
            onExpansionChanged: (expanded) {
              _saveAwardsExpansionState(expanded); // Persist the state
              setState(() {
                _awardsExpanded = expanded;
              });
            },
            leading:
                const Icon(Icons.emoji_events, size: 28, color: Colors.amber),
            title: Text(
              loc.awards,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            children: [
              // Awards Content
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Team Awards Section
                    if (!kIsWeb || teamAwards.isNotEmpty) ...[
                      Row(
                        children: [
                          const Icon(Icons.emoji_events, size: 20),
                          const SizedBox(width: 8),
                          Text(
                            'Team Awards',
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                          ),

                          const Spacer(),
                          // Add button (mobile only)
                          if (!kIsWeb) ...[
                            IconButton(
                              icon: const Icon(Icons.add, size: 20),
                              onPressed: () => _showAddTeamAwardDialog(season),
                              tooltip: 'Add Team Award',
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (teamAwards.isNotEmpty)
                        if (kIsWeb)
                          // Carousel layout for web (autoplays when expanded)
                          LayoutBuilder(
                            builder: (context, constraints) {
                              // Height tuned to approximate the grid card size
                              final height =
                                  constraints.maxWidth > 800 ? 360.0 : 180.0;
                              return Column(
                                children: [
                                  CarouselSlider.builder(
                                    carouselController: _teamAwardsController,
                                    itemCount: teamAwards.length,
                                    options: CarouselOptions(
                                      height: height,
                                      viewportFraction: 0.35,
                                      enlargeCenterPage: true,
                                      enlargeFactor: 0.2,
                                      autoPlay: _awardsExpanded,
                                      autoPlayInterval:
                                          const Duration(seconds: 4),
                                      autoPlayAnimationDuration:
                                          const Duration(milliseconds: 800),
                                      autoPlayCurve: Curves.fastOutSlowIn,
                                      pauseAutoPlayOnTouch: true,
                                      onPageChanged: (index, reason) {
                                        setState(() {
                                          _teamCurrentPage = index;
                                        });
                                      },
                                    ),
                                    itemBuilder: (context, index, realIndex) {
                                      final isActive =
                                          index == _teamCurrentPage;
                                      return AnimatedScale(
                                        scale: isActive ? 1.0 : 0.95,
                                        duration:
                                            const Duration(milliseconds: 300),
                                        curve: Curves.easeOutCubic,
                                        child: Container(
                                          margin: const EdgeInsets.symmetric(
                                              horizontal: 8.0),
                                          decoration: isActive
                                              ? BoxDecoration(
                                                  borderRadius:
                                                      BorderRadius.circular(12),
                                                  boxShadow: [
                                                    BoxShadow(
                                                      color: Colors.blue
                                                          .withOpacity(0.3),
                                                      blurRadius: 12,
                                                      spreadRadius: 2,
                                                    ),
                                                  ],
                                                )
                                              : null,
                                          child: _buildTeamAwardGridCard(
                                              teamAwards[index], season),
                                        ),
                                      );
                                    },
                                  ),
                                ],
                              );
                            },
                          )
                        else
                          // List layout for mobile
                          Column(
                            children: teamAwards
                                .map((award) =>
                                    _buildTeamAwardCard(award, season))
                                .toList(),
                          ),
                      if (teamAwards.isEmpty && !kIsWeb)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8.0),
                          child: Text(
                            'No team awards yet. Tap + to add one!',
                            style: TextStyle(
                              fontSize: 14,
                              color: Colors.grey[600],
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ),
                      if (playerAwards.isNotEmpty) const Divider(height: 24),
                    ],

                    // Player Awards Section
                    if (!kIsWeb || playerAwards.isNotEmpty) ...[
                      Row(
                        children: [
                          const Icon(Icons.person, size: 20),
                          const SizedBox(width: 8),
                          Text(
                            'Player Awards',
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                          ),
                          const Spacer(),
                          if (!kIsWeb) ...[
                            IconButton(
                              icon: const Icon(Icons.add, size: 20),
                              onPressed: () =>
                                  _showAddPlayerAwardDialog(season),
                              tooltip: 'Add Player Award',
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (playerAwards.isNotEmpty)
                        if (kIsWeb)
                          // Carousel layout for web (autoplays when expanded)
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final height =
                                  constraints.maxWidth > 800 ? 360.0 : 180.0;
                              return Column(
                                children: [
                                  CarouselSlider.builder(
                                    carouselController: _playerAwardsController,
                                    itemCount: playerAwards.length,
                                    options: CarouselOptions(
                                      height: height,
                                      viewportFraction: 0.35,
                                      enlargeCenterPage: true,
                                      enlargeFactor: 0.2,
                                      autoPlay: _awardsExpanded,
                                      autoPlayInterval:
                                          const Duration(seconds: 4),
                                      autoPlayAnimationDuration:
                                          const Duration(milliseconds: 800),
                                      autoPlayCurve: Curves.fastOutSlowIn,
                                      pauseAutoPlayOnTouch: true,
                                      onPageChanged: (index, reason) {
                                        setState(() {
                                          _playerCurrentPage = index;
                                        });
                                      },
                                    ),
                                    itemBuilder: (context, index, realIndex) {
                                      final awardData = playerAwards[index];
                                      final isActive =
                                          index == _playerCurrentPage;
                                      return AnimatedScale(
                                        scale: isActive ? 1.0 : 0.95,
                                        duration:
                                            const Duration(milliseconds: 300),
                                        curve: Curves.easeOutCubic,
                                        child: Container(
                                          margin: const EdgeInsets.symmetric(
                                              horizontal: 8.0),
                                          decoration: isActive
                                              ? BoxDecoration(
                                                  borderRadius:
                                                      BorderRadius.circular(12),
                                                  boxShadow: [
                                                    BoxShadow(
                                                      color: Colors.blue
                                                          .withOpacity(0.3),
                                                      blurRadius: 12,
                                                      spreadRadius: 2,
                                                    ),
                                                  ],
                                                )
                                              : null,
                                          child: _buildPlayerAwardGridCard(
                                            awardData['award'] as PlayerAward,
                                            awardData['player'] as Player,
                                            season,
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ],
                              );
                            },
                          )
                        else
                          // List layout for mobile
                          Column(
                            children: playerAwards
                                .map((awardData) => _buildPlayerAwardCard(
                                      awardData['award'] as PlayerAward,
                                      awardData['player'] as Player,
                                      season,
                                    ))
                                .toList(),
                          ),
                      if (playerAwards.isEmpty && !kIsWeb)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8.0),
                          child: Text(
                            'No player awards yet. Tap + to add one!',
                            style: TextStyle(
                              fontSize: 14,
                              color: Colors.grey[600],
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildAwardsSectionSkeleton() {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      elevation: 4, // Match the actual card elevation
      child: Container(
        height: 56, // Approximate height of ExpansionTile header
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            // Icon Skeleton
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: Colors.amber.withValues(alpha: 0.2),
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 16), // Match ExpansionTile leading spacing
            // Title Skeleton
            Container(
              width: 100,
              height: 20,
              decoration: BoxDecoration(
                color: Theme.of(context)
                    .colorScheme
                    .onSurface
                    .withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const Spacer(),
            // Expand Icon Skeleton (optional, but good for realism)
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: Theme.of(context)
                    .colorScheme
                    .onSurface
                    .withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<List<Map<String, dynamic>>> _loadPlayerAwards(int seasonId) async {
    try {
      // Get all player awards for this season
      final results = await DatabaseService.instance
          .query('PlayerAwards', orderByChild: 'seasonId', equalTo: seasonId);

      final List<Map<String, dynamic>> awardWithPlayers = [];

      for (var result in results) {
        final award = PlayerAward.fromMap(result);
        // Load the player for this award
        final player =
            await Player.singleFromIdSeasonId(award.playerId, seasonId);
        if (player != null) {
          if (player.displayImageForProfile == null) {
            final latestImages = await player.findLatestAvailableImages();
            player.profileImage = latestImages['profileImage'];
            player.actionPhoto = latestImages['actionPhoto'];
            player.headshot = latestImages['headshot'];
          }
          awardWithPlayers.add({
            'award': award,
            'player': player,
          });
        }
      }

      // Sort by player name
      awardWithPlayers.sort((a, b) => (a['player'] as Player)
          .displayName
          .compareTo((b['player'] as Player).displayName));

      return awardWithPlayers;
    } catch (e) {
      print('Error loading player awards: $e');
      return [];
    }
  }

  Future<List<TeamAward>> _loadTeamAwards(int seasonId) async {
    try {
      return await TeamAward.listFromSeasonId(seasonId);
    } catch (e) {
      print('Error loading team awards: $e');
      return [];
    }
  }

  Widget _buildTeamAwardCard(TeamAward award, Season season) {
    return AwardCard(
      title: award.title,
      description: award.description,
      imageUrl: award.imageUrl,
      variant: AwardCardVariant.list,
      iconColor: Colors.amber,
      isWeb: kIsWeb,
      isPromoted: award.isPromoted,
      onTap: () => _showTeamAwardDetailsDialog(award),
      onEdit:
          !kIsWeb ? () => _showAddTeamAwardDialog(season, award: award) : null,
      onDelete: !kIsWeb ? () => _deleteTeamAward(award) : null,
      onPromote: !kIsWeb ? () => _promoteAwardToAccomplishment(award) : null,
    );
  }

  Widget _buildTeamAwardGridCard(TeamAward award, Season season) {
    return AwardCard(
      title: award.title,
      description: award.description,
      imageUrl: award.imageUrl,
      variant: AwardCardVariant.grid,
      heroTag: 'team_award_${award.id}',
      iconColor: Colors.amber,
      onTap: () => _showTeamAwardDetailsDialog(award),
    );
  }

  String? _getPlayerAwardImageUrl(PlayerAward award, Player player) {
    if (award.imageUrl != null && award.imageUrl!.isNotEmpty) {
      return award.imageUrl;
    }
    if (player.profileImage != null && player.profileImage!.isNotEmpty) {
      return player.profileImage;
    }
    if (player.actionPhoto != null && player.actionPhoto!.isNotEmpty) {
      return player.actionPhoto;
    }
    if (player.headshot != null && player.headshot!.isNotEmpty) {
      return player.headshot;
    }
    return null;
  }

  Widget _buildPlayerAwardCard(
      PlayerAward award, Player player, Season season) {
    final awardImageUrl = _getPlayerAwardImageUrl(award, player);

    return AwardCard(
      title: award.title,
      description: player.displayName,
      imageUrl: awardImageUrl,
      variant: AwardCardVariant.list,
      iconColor: Colors.grey,
      customIcon: Icons.person,
      onTap: () {
        final databaseId = DatabaseService.instance.publicShareId;
        if (databaseId != null) {
          NavigationHelper.navigateTo(
            context,
            '/team/$databaseId/season/${season.id}/players/${player.id}',
          );
        }
      },
      onEdit: !kIsWeb
          ? () =>
              _showAddPlayerAwardDialog(season, award: award, player: player)
          : null,
      onDelete: !kIsWeb ? () => _deletePlayerAward(award, season) : null,
    );
  }

  Widget _buildPlayerAwardGridCard(
      PlayerAward award, Player player, Season season) {
    final awardImageUrl = _getPlayerAwardImageUrl(award, player);

    return AwardCard(
      title: award.title,
      description: player.displayName,
      imageUrl: awardImageUrl,
      variant: AwardCardVariant.grid,
      heroTag: 'player_award_${award.id}_${player.id}',
      iconColor: Colors.grey,
      customIcon: Icons.person,
      onTap: () => _showPlayerAwardDetailsDialog(award, player),
    );
  }

  void _showAddTeamAwardDialog(Season season, {TeamAward? award}) {
    final loc = AppLocalizations.of(context)!;
    final isEdit = award != null;
    final titleController = TextEditingController(text: award?.title ?? '');
    final descriptionController =
        TextEditingController(text: award?.description ?? '');
    final urlController = TextEditingController(text: award?.url ?? '');
    String? imageUrl = award?.imageUrl;
    bool isUploadingImage = false;

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(isEdit ? 'Edit Team Award' : 'Add Team Award'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleController,
                  decoration: const InputDecoration(
                    labelText: 'Award Title *',
                    hintText: 'e.g., Tournament Champions, League Winners',
                  ),
                  textCapitalization: TextCapitalization.words,
                  autofocus: true,
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: descriptionController,
                  decoration: const InputDecoration(
                    labelText: 'Description',
                    hintText: 'Optional details',
                  ),
                  maxLines: 2,
                  textCapitalization: TextCapitalization.sentences,
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: urlController,
                  decoration: const InputDecoration(
                    labelText: 'URL',
                    hintText: 'Optional link (e.g., article, photo)',
                    prefixIcon: Icon(Icons.link),
                  ),
                  keyboardType: TextInputType.url,
                ),
                const SizedBox(height: 16),
                // Image upload section
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Award Image',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 8),
                    if (imageUrl != null && imageUrl!.isNotEmpty)
                      Stack(
                        children: [
                          Container(
                            width: 200,
                            height: 200,
                            decoration: BoxDecoration(
                              border: Border.all(color: Colors.grey),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: TappableImage.network(
                              imageUrl: imageUrl!,
                              fit: BoxFit.cover,
                              borderRadius: BorderRadius.circular(8),
                              heroTag: 'team_award_edit_preview',
                            ),
                          ),
                          Positioned(
                            top: 4,
                            right: 4,
                            child: IconButton(
                              icon: const Icon(Icons.close, color: Colors.red),
                              onPressed: () {
                                setState(() {
                                  imageUrl = null;
                                });
                              },
                              style: IconButton.styleFrom(
                                backgroundColor: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      )
                    else
                      OutlinedButton.icon(
                        onPressed: isUploadingImage || kIsWeb
                            ? null
                            : () async {
                                setState(() {
                                  isUploadingImage = true;
                                });
                                try {
                                  final pickedFile = await ImagePicker()
                                      .pickImage(source: ImageSource.gallery);
                                  if (pickedFile != null) {
                                    // Upload to Firebase Storage
                                    final storageRef = FirebaseStorage.instance
                                        .ref()
                                        .child(
                                            'award_images/${DateTime.now().millisecondsSinceEpoch}.jpg');
                                    await storageRef
                                        .putFile(File(pickedFile.path));
                                    final downloadUrl =
                                        await storageRef.getDownloadURL();
                                    setState(() {
                                      imageUrl = downloadUrl;
                                      isUploadingImage = false;
                                    });
                                  } else {
                                    setState(() {
                                      isUploadingImage = false;
                                    });
                                  }
                                } catch (e) {
                                  setState(() {
                                    isUploadingImage = false;
                                  });
                                  if (context.mounted) {
                                    String errorMessage =
                                        'Error uploading image';
                                    if (e
                                            .toString()
                                            .contains('not authorized') ||
                                        e.toString().contains('permission') ||
                                        e.toString().contains('unauthorized')) {
                                      errorMessage =
                                          'Not authorized to upload images. Please sign in on mobile to add images.';
                                    } else {
                                      errorMessage =
                                          'Error uploading image: ${e.toString()}';
                                    }
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(errorMessage),
                                        duration: const Duration(seconds: 5),
                                      ),
                                    );
                                  }
                                }
                              },
                        icon: isUploadingImage
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.image),
                        label: Text(
                          isUploadingImage
                              ? 'Uploading...'
                              : kIsWeb
                                  ? 'Image upload requires mobile app'
                                  : 'Pick Image',
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(loc.cancelButton),
            ),
            FilledButton(
              onPressed: isUploadingImage
                  ? null
                  : () {
                      final title = titleController.text.trim();

                      if (title.isEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Award title is required'),
                          ),
                        );
                        return;
                      }

                      _saveTeamAward(
                        season: season,
                        id: award?.id ?? DateTime.now().millisecondsSinceEpoch,
                        title: title,
                        description: descriptionController.text.trim(),
                        url: urlController.text.trim(),
                        imageUrl: imageUrl,
                      );

                      Navigator.pop(context);
                    },
              child: Text(isEdit ? loc.updateButton : loc.addButton),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _saveTeamAward({
    required Season season,
    required int id,
    required String title,
    String? description,
    String? url,
    String? imageUrl,
  }) async {
    try {
      final award = TeamAward(
        id: id,
        teamId: season.teamId,
        seasonId: season.id,
        title: title,
        description: description?.isEmpty == true ? null : description,
        imageUrl: imageUrl?.isEmpty == true ? null : imageUrl,
        url: url?.isEmpty == true ? null : url,
      );

      await award.save();

      if (mounted) {
        setState(() {
          // Clear cache to force reload of awards
          _awardsFutureCache.remove(season.id);
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Team award saved successfully')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error saving team award: ${e.toString()}')),
        );
      }
    }
  }

  Future<void> _promoteAwardToAccomplishment(TeamAward award) async {
    // If already promoted, just show a message or confirm strictly?
    // For now allow re-promoting but maybe warn?
    // Actually, distinct icon should prevent accidental re-promotion.

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Promote to Team Accomplishment'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Promote "${award.title}" to a team-wide accomplishment?'),
            const SizedBox(height: 16),
            const Text(
              'This will display this award on the main Team Dashboard for all visitors to see.',
              style: TextStyle(fontSize: 14),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Promote'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      try {
        // Promote with default display order (0 usually shows first/last depending on sort)
        // or we could append to end if we knew the count.
        // For simple UX, just promote.
        await award.promoteToAccomplishment(displayOrder: 999);

        // Update local award state to promoted
        final updatedAward = award.copyWith(isPromoted: true);
        await updatedAward.save();

        if (mounted) {
          setState(() {
            // Force reload
            _awardsFutureCache.remove(award.seasonId);
          });

          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text('Promoted to team accomplishment!'),
              action: SnackBarAction(
                label: 'View',
                onPressed: () {
                  // Navigate to team home page
                  final databaseId = DatabaseService.instance.publicShareId;
                  if (databaseId != null) {
                    NavigationHelper.navigateTo(
                      context,
                      '/team/$databaseId',
                    );
                  }
                },
              ),
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Error promoting award: ${e.toString()}'),
            ),
          );
        }
      }
    }
  }

  Future<void> _deleteTeamAward(TeamAward award) async {
    final loc = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Team Award'),
        content: Text('Delete "${award.title}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(loc.cancelButton),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(
              backgroundColor: Colors.red,
            ),
            child: Text(loc.delete),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        await award.delete();

        if (mounted) {
          setState(() {
            // Clear cache to force reload of awards
            _awardsFutureCache.remove(award.seasonId);
          });
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Team award deleted')),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
                content: Text('Error deleting team award: ${e.toString()}')),
          );
        }
      }
    }
  }

  Future<void> _deletePlayerAward(PlayerAward award, Season season) async {
    final loc = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Player Award'),
        content: Text('Delete "${award.title}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(loc.cancelButton),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(
              backgroundColor: Colors.red,
            ),
            child: Text(loc.delete),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        await award.delete();

        if (mounted) {
          setState(() {
            // Clear cache to force reload of awards
            _awardsFutureCache.remove(season.id);
          });
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Player award deleted')),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
                content: Text('Error deleting player award: ${e.toString()}')),
          );
        }
      }
    }
  }

  void _showTeamAwardDetailsDialog(TeamAward award) {
    AwardDetailDialog.show(
      context,
      title: award.title,
      description: award.description,
      imageUrl: award.imageUrl,
      url: award.url,
      headerIcon: Icons.emoji_events,
      headerIconColor: Colors.amber,
      heroTagPrefix: 'team_award_${award.id}',
    );
  }

  void _showPlayerAwardDetailsDialog(PlayerAward award, Player player) {
    final awardImageUrl = _getPlayerAwardImageUrl(award, player);

    AwardDetailDialog.show(
      context,
      title: award.title,
      description: award.description,
      imageUrl: awardImageUrl,
      url: award.url,
      headerIcon: Icons.emoji_events,
      headerIconColor: Colors.amber,
      heroTagPrefix: 'player_award_${award.id}_${player.id}',
      additionalContent: [
        // Player profile link
        InkWell(
          onTap: () {
            Navigator.pop(context);
            final databaseId = DatabaseService.instance.publicShareId;
            if (databaseId != null) {
              NavigationHelper.navigateTo(
                context,
                '/team/$databaseId/season/${award.seasonId}/players/${player.id}',
              );
            }
          },
          child: Container(
            padding: const EdgeInsets.all(12),
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: Colors.blue.shade50,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.blue.shade200),
            ),
            child: Row(
              children: [
                Icon(Icons.person, color: Colors.blue.shade700, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    player.displayName,
                    style: TextStyle(
                      color: Colors.blue.shade700,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Text(
                  'View Profile',
                  style: TextStyle(
                    color: Colors.blue.shade700,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(Icons.arrow_forward,
                    color: Colors.blue.shade700, size: 16),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _showAddPlayerAwardDialog(Season season,
      {PlayerAward? award, Player? player}) async {
    // Only supported on mobile
    if (kIsWeb) return;

    final isEdit = award != null;
    final titleController = TextEditingController(text: award?.title ?? '');
    final descriptionController =
        TextEditingController(text: award?.description ?? '');

    // Load available seasons
    List<Season> availableSeasons = [];
    try {
      availableSeasons = await Season.fromTeamId(season.teamId);
      if (!availableSeasons.any((s) => s.id == season.id)) {
        availableSeasons.add(season);
      }
    } catch (e) {
      debugPrint('Error loading seasons: $e');
      availableSeasons = [season];
    }

    // Determine selected season
    final initialSeasonId = award?.seasonId ?? season.id;
    Season? selectedSeason = availableSeasons.firstWhere(
      (s) => s.id == initialSeasonId,
      orElse: () => season,
    );

    Player? selectedPlayer =
        player ?? (season.players.isNotEmpty ? season.players.first : null);
    String? imageUrl = award?.imageUrl;
    File? imageFile;
    bool isUploadingImage = false;

    if (!mounted) return;

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(isEdit ? 'Edit Player Award' : 'Add Player Award'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (season.players.isEmpty) ...[
                  const Text(
                      'No players found for this season. Add players first.'),
                ] else ...[
                  DropdownButtonFormField<Player>(
                    initialValue: selectedPlayer,
                    decoration: const InputDecoration(
                      labelText: 'Player',
                    ),
                    items: season.players.map((p) {
                      return DropdownMenuItem(
                          value: p, child: Text(p.displayName));
                    }).toList(),
                    onChanged: (p) => setState(() => selectedPlayer = p),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<Season>(
                    initialValue: selectedSeason,
                    decoration: const InputDecoration(
                      labelText: 'Season',
                    ),
                    items: availableSeasons.map((s) {
                      return DropdownMenuItem(value: s, child: Text(s.name));
                    }).toList(),
                    onChanged: (s) => setState(() => selectedSeason = s),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: titleController,
                    decoration:
                        const InputDecoration(labelText: 'Award Title *'),
                    textCapitalization: TextCapitalization.words,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: descriptionController,
                    decoration: const InputDecoration(labelText: 'Description'),
                    maxLines: 2,
                  ),
                  const SizedBox(height: 12),
                  // Image picker button
                  if (imageUrl != null)
                    Stack(
                      children: [
                        TappableImage.network(
                          imageUrl: imageUrl!,
                          height: 150,
                          fit: BoxFit.cover,
                          borderRadius: BorderRadius.circular(8),
                          heroTag: 'game_photo_preview',
                        ),
                        Positioned(
                          top: 8,
                          right: 8,
                          child: IconButton(
                            icon: const Icon(Icons.close, color: Colors.red),
                            onPressed: () {
                              setState(() {
                                imageUrl = null;
                                imageFile = null;
                              });
                            },
                            style: IconButton.styleFrom(
                              backgroundColor: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    )
                  else
                    OutlinedButton.icon(
                      onPressed: isUploadingImage
                          ? null
                          : () async {
                              setState(() {
                                isUploadingImage = true;
                              });
                              try {
                                final pickedFile = await ImagePicker()
                                    .pickImage(source: ImageSource.gallery);
                                if (pickedFile != null) {
                                  setState(() {
                                    imageFile = File(pickedFile.path);
                                    isUploadingImage = false;
                                  });
                                } else {
                                  setState(() {
                                    isUploadingImage = false;
                                  });
                                }
                              } catch (e) {
                                setState(() {
                                  isUploadingImage = false;
                                });
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                          'Error picking image: ${e.toString()}'),
                                      duration: const Duration(seconds: 3),
                                    ),
                                  );
                                }
                              }
                            },
                      icon: isUploadingImage
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.image),
                      label:
                          Text(isUploadingImage ? 'Loading...' : 'Pick Image'),
                    ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: season.players.isEmpty || selectedPlayer == null
                  ? null
                  : () async {
                      final title = titleController.text.trim();
                      if (title.isEmpty ||
                          selectedPlayer == null ||
                          selectedSeason == null) {
                        ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                                content: Text(
                                    'Title, player, and season are required')));
                        return;
                      }

                      try {
                        String? finalImageUrl = imageUrl;
                        if (imageFile != null) {
                          final path =
                              'player_awards/${selectedPlayer!.id}_${DateTime.now().millisecondsSinceEpoch}';
                          final storageRef =
                              FirebaseStorage.instance.ref().child(path);
                          await storageRef.putFile(imageFile!);
                          finalImageUrl = await storageRef.getDownloadURL();
                        }

                        final awardId = isEdit
                            ? award.id
                            : DateTime.now().millisecondsSinceEpoch;

                        debugPrint(
                            'Saving player award: isEdit=$isEdit, id=$awardId, title=$title');

                        final a = PlayerAward(
                          id: awardId,
                          playerId: selectedPlayer!.id,
                          seasonId: selectedSeason!.id,
                          title: title,
                          description: descriptionController.text.trim().isEmpty
                              ? null
                              : descriptionController.text.trim(),
                          imageUrl: finalImageUrl,
                        );

                        await a.save();

                        if (mounted) {
                          // Clear cache before closing dialog to force immediate refresh
                          setState(() {
                            _awardsFutureCache.remove(season.id);
                          });

                          Navigator.pop(context);

                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                              content: Text(isEdit
                                  ? 'Player award updated'
                                  : 'Player award saved')));
                        }
                      } catch (e) {
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                              content:
                                  Text('Error saving award: ${e.toString()}')));
                        }
                      }
                    },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  Future<bool?> _confirmDeleteSeason(Season season) async {
    final loc = AppLocalizations.of(context)!;
    return showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: Text(loc.confirmDelete),
          content: Text(loc.areYouSureYouWantToDeleteThisSeason),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(loc.cancelButton),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(dialogContext).colorScheme.error,
              ),
              child: Text(loc.delete),
            ),
          ],
        );
      },
    );
  }

  Future<void> _deleteSeason(Season season) async {
    try {
      if (season.logoUrl != null && season.logoUrl!.isNotEmpty) {
        try {
          await FirebaseStorage.instance.refFromURL(season.logoUrl!).delete();
        } catch (_) {
          // Ignore if image does not exist in storage
        }
      }

      final seasonCandidates = await DatabaseService.instance
          .query('Seasons', orderByChild: 'id', equalTo: season.id);
      for (final c in seasonCandidates) {
        final k = c['_key']?.toString();
        if (k != null) {
          await DatabaseService.instance.delete('Seasons', key: k);
        }
      }

      final playerCandidates = await DatabaseService.instance
          .query('Players', orderByChild: 'seasonId', equalTo: season.id);
      for (final c in playerCandidates) {
        final k = c['_key']?.toString();
        if (k != null) {
          await DatabaseService.instance.delete('Players', key: k);
        }
      }

      final gameCandidates = await DatabaseService.instance
          .query('Games', orderByChild: 'seasonId', equalTo: season.id);
      for (final c in gameCandidates) {
        final k = c['_key']?.toString();
        if (k != null) {
          await DatabaseService.instance.delete('Games', key: k);
        }
      }

      final eventCandidates = await DatabaseService.instance
          .query('Events', orderByChild: 'seasonId', equalTo: season.id);
      for (final c in eventCandidates) {
        final k = c['_key']?.toString();
        if (k != null) {
          await DatabaseService.instance.delete('Events', key: k);
        }
      }

      if (mounted) {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        final loc = AppLocalizations.of(context)!;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${loc.errorMessage}: ${e.toString()}'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }

  Future<void> _showEditSeasonNameDialog(Season season) async {
    final loc = AppLocalizations.of(context)!;
    final nameController = TextEditingController(text: season.name);
    String? logoUrl = season.logoUrl;
    bool isUploadingImage = false;
    bool shouldDelete = false;

    // Capture context before async gap
    final dialogContext = context;

    final result = await showDialog<bool>(
      context: dialogContext,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            return AlertDialog(
              title: Text(loc.editSeasonName),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: nameController,
                      decoration: InputDecoration(
                        labelText: loc.seasonName,
                      ),
                      autofocus: true,
                      textCapitalization: TextCapitalization.words,
                    ),
                    if (!kIsWeb) ...[
                      const SizedBox(height: 16),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Season Image',
                            style: Theme.of(dialogContext).textTheme.bodyMedium,
                          ),
                          const SizedBox(height: 8),
                          if (logoUrl != null && logoUrl!.isNotEmpty) ...[
                            Stack(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: Image.network(
                                    logoUrl!,
                                    height: 150,
                                    width: 240,
                                    fit: BoxFit.cover,
                                    errorBuilder: (context, error, stackTrace) {
                                      return Container(
                                        height: 150,
                                        width: 240,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .surfaceContainerHighest,
                                        child: Center(
                                          child: Icon(
                                            Icons.image_not_supported,
                                            size: 40,
                                            color: Theme.of(context)
                                                .colorScheme
                                                .outline,
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                                Positioned(
                                  top: 4,
                                  right: 4,
                                  child: IconButton(
                                    icon: const Icon(Icons.close, size: 18),
                                    onPressed: isUploadingImage
                                        ? null
                                        : () {
                                            setDialogState(() {
                                              logoUrl = null;
                                            });
                                          },
                                    style: IconButton.styleFrom(
                                      backgroundColor: Colors.red,
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.all(4),
                                      minimumSize: const Size(28, 28),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                          ],
                          OutlinedButton.icon(
                            onPressed: isUploadingImage
                                ? null
                                : () async {
                                    setDialogState(() {
                                      isUploadingImage = true;
                                    });
                                    try {
                                      final pickedFile = await ImagePicker()
                                          .pickImage(
                                              source: ImageSource.gallery);
                                      if (pickedFile != null) {
                                        final storageRef = FirebaseStorage
                                            .instance
                                            .ref()
                                            .child(
                                                'player_images/${DateTime.now().millisecondsSinceEpoch}.jpg');
                                        await storageRef
                                            .putFile(File(pickedFile.path));
                                        final downloadUrl =
                                            await storageRef.getDownloadURL();
                                        setDialogState(() {
                                          logoUrl = downloadUrl;
                                          isUploadingImage = false;
                                        });
                                      } else {
                                        setDialogState(() {
                                          isUploadingImage = false;
                                        });
                                      }
                                    } catch (e) {
                                      setDialogState(() {
                                        isUploadingImage = false;
                                      });
                                      if (dialogContext.mounted) {
                                        ScaffoldMessenger.of(dialogContext)
                                            .showSnackBar(
                                          SnackBar(
                                            content: Text(
                                                'Error uploading image: ${e.toString()}'),
                                            backgroundColor:
                                                Theme.of(dialogContext)
                                                    .colorScheme
                                                    .error,
                                          ),
                                        );
                                      }
                                    }
                                  },
                            icon: isUploadingImage
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2),
                                  )
                                : Icon(logoUrl != null && logoUrl!.isNotEmpty
                                    ? Icons.edit
                                    : Icons.add_photo_alternate),
                            label: Text(
                              isUploadingImage
                                  ? 'Uploading...'
                                  : (logoUrl != null && logoUrl!.isNotEmpty
                                      ? 'Change Image'
                                      : 'Add Image'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                if (!kIsWeb)
                  TextButton(
                    onPressed: isUploadingImage
                        ? null
                        : () async {
                            final confirmed =
                                await _confirmDeleteSeason(season);
                            if (confirmed == true && dialogContext.mounted) {
                              shouldDelete = true;
                              Navigator.of(dialogContext).pop(false);
                            }
                          },
                    style: TextButton.styleFrom(
                      foregroundColor:
                          Theme.of(dialogContext).colorScheme.error,
                    ),
                    child: Text(loc.delete),
                  ),
                TextButton(
                  onPressed: isUploadingImage
                      ? null
                      : () => Navigator.of(dialogContext).pop(false),
                  child: Text(loc.cancelButton),
                ),
                ElevatedButton(
                  onPressed: isUploadingImage
                      ? null
                      : () {
                          final newName = nameController.text.trim();
                          if (newName.isEmpty) {
                            ScaffoldMessenger.of(dialogContext).showSnackBar(
                              SnackBar(content: Text(loc.seasonNameRequired)),
                            );
                            return;
                          }
                          Navigator.of(dialogContext).pop(true);
                        },
                  child: Text(loc.save),
                ),
              ],
            );
          },
        );
      },
    );

    if (shouldDelete) {
      await _deleteSeason(season);
    } else if (result == true) {
      final newName = nameController.text.trim();
      final nameChanged = newName != season.name;
      final logoChanged = logoUrl != season.logoUrl;
      if (newName.isNotEmpty && (nameChanged || logoChanged)) {
        try {
          if (logoChanged &&
              season.logoUrl != null &&
              season.logoUrl!.isNotEmpty) {
            try {
              await FirebaseStorage.instance
                  .refFromURL(season.logoUrl!)
                  .delete();
            } catch (_) {
              // Ignore if old image does not exist in storage
            }
          }

          // Update season in database
          await DatabaseService.instance.update(
            'Seasons',
            {
              'name': newName,
              'logoUrl': logoUrl,
            },
            key: season.id.toString(),
          );

          final updatedSeason = Season(
            id: season.id,
            name: newName,
            teamId: season.teamId,
            logoUrl: logoUrl,
            isFromImport: season.isFromImport,
          )
            ..team = season.team
            ..games = season.games
            ..players = season.players
            ..teams = season.teams;
          season.logoUrl = logoUrl;
          widget.season.logoUrl = logoUrl;

          setState(() {
            _seasonFuture = Future.value(updatedSeason);
          });

          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(loc.seasonNameUpdated)),
            );
          }
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('${loc.errorMessage}: ${e.toString()}'),
                backgroundColor: Theme.of(context).colorScheme.error,
              ),
            );
          }
        }
      }
    }

    // Dispose controller after dialog animation completes
    WidgetsBinding.instance.addPostFrameCallback((_) {
      nameController.dispose();
    });
  }

  Widget _buildSeasonSkeleton(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Container(
          width: 120,
          height: 24,
          decoration: BoxDecoration(
            color:
                Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(4),
          ),
        ),
      ),
      body: Column(
        children: [
          // Header Section Skeleton
          Center(
            child: Column(
              children: [
                const SizedBox(height: 16),
                // Breadcrumbs skeleton
                Container(
                  width: 200,
                  height: 16,
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .onSurface
                        .withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(height: 16),
                // Season Record Skeleton (Badge style)
                Container(
                  margin: const EdgeInsets.symmetric(horizontal: 16),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest
                        .withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(25),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _buildSkeletonStatBadge(context),
                      const SizedBox(width: 8),
                      _buildSkeletonStatBadge(context),
                      const SizedBox(width: 8),
                      _buildSkeletonStatBadge(context),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          // Scrollable Content Skeleton
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // Awards Section Skeleton
                Card(
                  margin: const EdgeInsets.only(bottom: 16),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                  child: Container(
                    height: 56, // Height of collapsed ExpansionTile
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            color: Colors.amber.withValues(alpha: 0.2),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Container(
                            height: 16,
                            decoration: BoxDecoration(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurface
                                  .withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                // Game List Skeleton
                ...List.generate(5, (index) => _buildGameCardSkeleton(context)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSkeletonStatBadge(BuildContext context) {
    return Container(
      width: 60,
      height: 70,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
      ),
    );
  }

  Widget _buildGameCardSkeleton(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      height: 80,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Row(
            children: [
              // Thumbnail/Link placeholder
              Container(
                width: 40,
                height: 28,
                decoration: BoxDecoration(
                  color: Theme.of(context)
                      .colorScheme
                      .onSurface
                      .withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(width: 16),
              // Content
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    // Title
                    Container(
                      width: 150,
                      height: 16,
                      decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .onSurface
                            .withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(height: 8),
                    // Subtitle
                    Container(
                      width: 100,
                      height: 12,
                      decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .onSurface
                            .withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ],
                ),
              ),
              // Expand Icon placeholder
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: Theme.of(context)
                      .colorScheme
                      .onSurface
                      .withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _goToGame(Game game, Season season) async {
    final databaseId = DatabaseService.instance.publicShareId;
    if (databaseId == null) return;

    try {
      debugPrint(
          'SeasonPage: Navigating to game. Season loaded? Team: ${season.team.fullName}');
    } catch (e) {
      debugPrint(
          'SeasonPage: Navigating to game. Season NOT loaded! Error: $e');
    }

    // Use NavigationHelper for platform-appropriate navigation
    NavigationHelper.navigateTo(
      context,
      '/team/$databaseId/season/${season.id}/game/${game.id}',
      extra: {'season': season, 'game': game},
    );
  }

  /// Format time in 12-hour format with AM/PM
  String _formatTime12Hour(DateTime dateTime) {
    int hour = dateTime.hour;
    final minute = dateTime.minute.toString().padLeft(2, '0');
    final period = hour >= 12 ? 'PM' : 'AM';

    // Convert to 12-hour format
    if (hour == 0) {
      hour = 12; // Midnight
    } else if (hour > 12) {
      hour = hour - 12;
    }

    return '$hour:$minute $period';
  }

  void _showGameOptions(Game game, Season season) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        final loc = AppLocalizations.of(context)!;
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 5,
                margin: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.grey[300],
                  borderRadius: BorderRadius.circular(2.5),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.edit),
                title: Text(loc.editGame),
                onTap: () {
                  Navigator.pop(context);
                  _showGame(game: game, season: season);
                },
              ),
              ListTile(
                leading: Icon(SportStrategy.current.sportIcon),
                title: Text(loc.goToGame),
                onTap: () {
                  Navigator.pop(context);
                  _goToGame(game, season);
                },
              ),
              const SizedBox(height: 10),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showPhoto(BuildContext context, String? logoUrl) async {
    if (logoUrl == null || logoUrl.isEmpty) {
      return;
    }

    await showDialog(
      context: context,
      builder: (context) {
        return Dialog(
          child: PhotoView(
            imageProvider: NetworkImage(logoUrl),
          ),
        );
      },
    );
  }
}
