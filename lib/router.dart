import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:team_sync/core/services/database_service.dart';
import 'package:team_sync/core/widgets/common/page_skeleton.dart';
import 'package:team_sync/features/data_import/widgets/data_import_page.dart';
import 'package:team_sync/features/games/models/game.dart';
import 'package:team_sync/features/games/widgets/game_page.dart';
import 'package:team_sync/features/players/models/player.dart';
import 'package:team_sync/features/players/widgets/player_profile_page.dart';
import 'package:team_sync/features/players/widgets/players_page.dart';
import 'package:team_sync/features/seasons/models/season.dart';
import 'package:team_sync/features/seasons/widgets/history_versus_page.dart';
import 'package:team_sync/features/seasons/widgets/record_holders_page.dart';
import 'package:team_sync/features/seasons/widgets/season_page.dart';
import 'package:team_sync/features/seasons/widgets/season_stats_page.dart';
import 'package:team_sync/features/settings/widgets/settings_page.dart';
import 'package:team_sync/features/teams/models/team.dart';
import 'package:team_sync/features/teams/widgets/team_home_page.dart';
import 'package:team_sync/l10n/app_localizations.dart';

/// Router for TeamSync app with distinct URLs for each page.
///
/// Pages handle their own data loading using FutureBuilder internally.
/// The router only provides IDs via path parameters and memoizes deep-link
/// futures via [_RouteFutureLoader] so rebuilds do not re-trigger DB calls.
final router = GoRouter(
  initialLocation: '/',
  errorBuilder: (context, state) {
    final uriPath = state.uri.path;
    debugPrint('Router error for $uriPath: ${state.error}');

    // Preserve OAuth redirect handling if an auth callback hits an unknown path.
    if (state.uri.queryParameters.containsKey('code') ||
        state.uri.queryParameters.containsKey('oauth_token')) {
      return const TeamHomePage();
    }

    final loc = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(loc?.databaseNotFound ?? 'Not Found'),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.error_outline, size: 48, color: Colors.red),
              const SizedBox(height: 16),
              Text(
                loc?.errorMessage(state.error?.toString() ?? uriPath) ??
                    'Page not found: $uriPath',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              ElevatedButton(
                onPressed: () => context.go('/'),
                child: const Text('Home'),
              ),
            ],
          ),
        ),
      ),
    );
  },
  routes: [
    // ==================== TEAM ROUTES ====================

    TransitionGoRoute(
      path: '/',
      name: 'home',
      builder: (context, state) => const TeamHomePage(),
    ),

    TransitionGoRoute(
      path: '/team/:databaseId',
      name: 'team',
      builder: (context, state) {
        final databaseId = state.pathParameters['databaseId']!;
        return TeamHomePage(databaseId: databaseId);
      },
      routes: [
        // ==================== SEASON ROUTES (nested under team) ====================

        TransitionGoRoute(
          path: 'season/:seasonId',
          name: 'season',
          builder: (context, state) {
            final seasonId = int.tryParse(state.pathParameters['seasonId'] ?? '');
            if (seasonId == null) {
              return _RouteErrorView(
                messageBuilder: (loc) => loc?.seasonNotFound ?? 'Season not found',
              );
            }

            Season? season;
            var initialViewType = SeasonViewType.list;

            if (state.extra is Season) {
              season = state.extra as Season;
            } else if (state.extra is Map) {
              final map = state.extra as Map;
              if (map['season'] is Season) {
                season = map['season'] as Season;
              }
              if (map['viewType'] is SeasonViewType) {
                initialViewType = map['viewType'] as SeasonViewType;
              }
            }

            if (season != null) {
              return SeasonPage(
                  season: season, initialViewType: initialViewType);
            }

            final databaseId = state.pathParameters['databaseId'];
            return _RouteFutureLoader<Season?>(
              cacheKey: 'season:$databaseId:$seasonId',
              createFuture: () => _openDatabaseAndLoadSeason(databaseId, seasonId),
              loading: (_) => PageSkeleton.list(),
              onError: (_, error) => _RouteErrorView(
                messageBuilder: (loc) =>
                    loc?.errorMessage(error.toString()) ??
                    'Error loading season: $error',
              ),
              builder: (context, loadedSeason) {
                if (loadedSeason == null) {
                  return _RouteErrorView(
                    messageBuilder: (loc) =>
                        loc?.seasonNotFound ?? 'Season not found',
                  );
                }
                return SeasonPage(
                    season: loadedSeason, initialViewType: initialViewType);
              },
            );
          },
          routes: [
            // Season stats page
            TransitionGoRoute(
              path: 'stats',
              name: 'season-stats',
              builder: (context, state) {
                final seasonId =
                    int.tryParse(state.pathParameters['seasonId'] ?? '');
                if (seasonId == null) {
                  return _RouteErrorView(
                    messageBuilder: (loc) =>
                        loc?.seasonNotFound ?? 'Season not found',
                  );
                }

                final season =
                    (state.extra is Season) ? state.extra as Season : null;
                if (season != null) {
                  return SeasonStatsPage(season: season);
                }

                final databaseId = state.pathParameters['databaseId'];
                return _RouteFutureLoader<Season?>(
                  cacheKey: 'season-stats:$databaseId:$seasonId',
                  createFuture: () =>
                      _openDatabaseAndLoadSeason(databaseId, seasonId),
                  loading: (_) => PageSkeleton.list(),
                  onError: (_, error) => _RouteErrorView(
                    messageBuilder: (loc) =>
                        loc?.errorMessage(error.toString()) ??
                        'Error loading season: $error',
                  ),
                  builder: (context, loadedSeason) {
                    if (loadedSeason == null) {
                      return _RouteErrorView(
                        messageBuilder: (loc) =>
                            loc?.seasonNotFound ?? 'Season not found',
                      );
                    }
                    return SeasonStatsPage(season: loadedSeason);
                  },
                );
              },
            ),

            // Players page
            TransitionGoRoute(
              path: 'players',
              name: 'season-players',
              builder: (context, state) {
                final seasonId =
                    int.tryParse(state.pathParameters['seasonId'] ?? '');
                if (seasonId == null) {
                  return _RouteErrorView(
                    messageBuilder: (loc) =>
                        loc?.seasonNotFound ?? 'Season not found',
                  );
                }

                final season =
                    (state.extra is Season) ? state.extra as Season : null;
                if (season != null) {
                  return PlayersPage(season: season);
                }

                final databaseId = state.pathParameters['databaseId'];
                return _RouteFutureLoader<Season?>(
                  cacheKey: 'season-players:$databaseId:$seasonId',
                  createFuture: () =>
                      _openDatabaseAndLoadSeason(databaseId, seasonId),
                  loading: (_) => PageSkeleton.grid(),
                  onError: (_, error) => _RouteErrorView(
                    messageBuilder: (loc) =>
                        loc?.errorMessage(error.toString()) ??
                        'Error loading season: $error',
                  ),
                  builder: (context, loadedSeason) {
                    if (loadedSeason == null) {
                      return _RouteErrorView(
                        messageBuilder: (loc) =>
                            loc?.seasonNotFound ?? 'Season not found',
                      );
                    }
                    return PlayersPage(season: loadedSeason);
                  },
                );
              },
              routes: [
                // Player profile page
                TransitionGoRoute(
                  path: ':playerId',
                  name: 'player-profile',
                  builder: (context, state) {
                    final seasonId =
                        int.tryParse(state.pathParameters['seasonId'] ?? '');
                    final playerId =
                        int.tryParse(state.pathParameters['playerId'] ?? '');
                    if (seasonId == null || playerId == null) {
                      return _RouteErrorView(
                        messageBuilder: (loc) =>
                            loc?.playerNotFound ?? 'Player not found',
                      );
                    }

                    final extras = state.extra as Map<String, dynamic>?;
                    Player? player;
                    if (extras?['player'] is Player) {
                      player = extras?['player'] as Player;
                    }

                    Season? season;
                    if (extras?['season'] is Season) {
                      season = extras?['season'] as Season;
                    }

                    if (player != null && season != null) {
                      return PlayerProfilePage(
                        player: player,
                        currentSeason: season,
                      );
                    }

                    final databaseId = state.pathParameters['databaseId'];
                    return _RouteFutureLoader<Map<String, dynamic>?>(
                      cacheKey: 'player-profile:$databaseId:$seasonId:$playerId',
                      createFuture: () =>
                          _loadPlayerAndSeason(seasonId, playerId, databaseId),
                      loading: (_) => PageSkeleton.details(hasAppBar: false),
                      onError: (_, error) => _RouteErrorView(
                        messageBuilder: (loc) =>
                            loc?.errorMessage(error.toString()) ??
                            'Error loading player: $error',
                      ),
                      builder: (context, data) {
                        if (data != null &&
                            data['player'] is Player &&
                            data['season'] is Season) {
                          return PlayerProfilePage(
                            player: data['player'] as Player,
                            currentSeason: data['season'] as Season,
                          );
                        }
                        return _RouteErrorView(
                          messageBuilder: (loc) =>
                              loc?.playerNotFound ?? 'Player not found',
                        );
                      },
                    );
                  },
                ),
              ],
            ),

            // Game page
            TransitionGoRoute(
              path: 'game/:gameId',
              name: 'game',
              builder: (context, state) {
                final gameId = int.tryParse(state.pathParameters['gameId'] ?? '');
                if (gameId == null) {
                  return _RouteErrorView(
                    messageBuilder: (loc) =>
                        loc?.errorLoadingDatabase ?? 'Game not found',
                  );
                }

                final extras = state.extra as Map<String, dynamic>?;

                Season? season;
                if (extras?['season'] is Season) {
                  season = extras?['season'] as Season;
                } else if (extras?['season'] is Map) {
                  try {
                    season = Season.fromMap(extras!['season'] as Map);
                  } catch (e) {
                    debugPrint('Router: Failed to parse season from map: $e');
                  }
                }

                Game? game;
                if (extras?['game'] is Game) {
                  game = extras?['game'] as Game;
                } else if (extras?['game'] is Map) {
                  game = null;
                  season = null;
                }

                if (season != null && game != null) {
                  return GamePage(season: season, game: game);
                }

                final databaseId = state.pathParameters['databaseId'];
                return _RouteFutureLoader<Game?>(
                  cacheKey: 'game:$databaseId:$gameId',
                  createFuture: () => _openDatabaseAndLoadGame(databaseId, gameId),
                  loading: (_) => PageSkeleton.details(),
                  onError: (_, error) => _RouteErrorView(
                    messageBuilder: (loc) =>
                        loc?.errorMessage(error.toString()) ??
                        'Error loading game: $error',
                  ),
                  builder: (context, loadedGame) {
                    if (loadedGame == null) {
                      return _RouteErrorView(
                        messageBuilder: (loc) =>
                            loc?.errorLoadingDatabase ?? 'Game not found',
                      );
                    }
                    return GamePage(
                      season: null,
                      game: loadedGame,
                      databaseId: databaseId,
                    );
                  },
                );
              },
            ),
          ],
        ),

        // ==================== TEAM STATS ROUTES ====================

        TransitionGoRoute(
          path: 'history',
          name: 'history-versus',
          builder: (context, state) {
            final team = state.extra as Team?;
            if (team != null) {
              return HistoryVersusPage(team: team);
            }

            final databaseId = state.pathParameters['databaseId']!;
            return _RouteFutureLoader<Team?>(
              cacheKey: 'history:$databaseId',
              createFuture: () => _loadTeamByDatabaseId(databaseId),
              loading: (_) => PageSkeleton.list(),
              onError: (_, error) => _RouteErrorView(
                messageBuilder: (loc) =>
                    loc?.errorMessage(error.toString()) ??
                    'Error loading team: $error',
              ),
              builder: (context, loadedTeam) {
                if (loadedTeam == null) {
                  return _RouteErrorView(
                    messageBuilder: (loc) =>
                        loc?.databaseNotFound ?? 'Team not found',
                  );
                }
                return HistoryVersusPage(team: loadedTeam);
              },
            );
          },
        ),

        TransitionGoRoute(
          path: 'records',
          name: 'record-holders',
          builder: (context, state) {
            final team = state.extra as Team?;
            if (team != null) {
              return RecordHoldersPage(team: team);
            }

            final databaseId = state.pathParameters['databaseId']!;
            return _RouteFutureLoader<Team?>(
              cacheKey: 'records:$databaseId',
              createFuture: () => _loadTeamByDatabaseId(databaseId),
              loading: (_) => PageSkeleton.list(),
              onError: (_, error) => _RouteErrorView(
                messageBuilder: (loc) =>
                    loc?.errorMessage(error.toString()) ??
                    'Error loading team: $error',
              ),
              builder: (context, loadedTeam) {
                if (loadedTeam == null) {
                  return _RouteErrorView(
                    messageBuilder: (loc) =>
                        loc?.databaseNotFound ?? 'Team not found',
                  );
                }
                return RecordHoldersPage(team: loadedTeam);
              },
            );
          },
        ),

        TransitionGoRoute(
          path: 'settings',
          name: 'team-settings',
          builder: (context, state) {
            final team = state.extra as Team?;
            if (team != null) {
              return SettingsPage(team: team);
            }

            final databaseId = state.pathParameters['databaseId']!;
            return _RouteFutureLoader<Team?>(
              cacheKey: 'settings:$databaseId',
              createFuture: () => _loadTeamByDatabaseId(databaseId),
              loading: (_) => PageSkeleton.list(),
              onError: (_, error) => _RouteErrorView(
                messageBuilder: (loc) =>
                    loc?.errorMessage(error.toString()) ??
                    'Error loading team: $error',
              ),
              builder: (context, loadedTeam) => SettingsPage(team: loadedTeam),
            );
          },
        ),

        // ==================== GLOBAL PLAYER ROUTE ====================
        TransitionGoRoute(
          path: 'player/:playerId',
          name: 'player-profile-global',
          builder: (context, state) {
            final playerId = int.tryParse(state.pathParameters['playerId'] ?? '');
            if (playerId == null) {
              return _RouteErrorView(
                messageBuilder: (loc) =>
                    loc?.playerNotFound ?? 'Player not found',
              );
            }

            final databaseId = state.pathParameters['databaseId'];
            return _RouteFutureLoader<Map<String, dynamic>?>(
              cacheKey: 'player-global:$databaseId:$playerId',
              createFuture: () => _loadPlayerGlobal(playerId, databaseId),
              loading: (_) => PageSkeleton.details(),
              onError: (_, error) => _RouteErrorView(
                messageBuilder: (loc) =>
                    loc?.errorMessage(error.toString()) ??
                    'Error loading player: $error',
              ),
              builder: (context, data) {
                if (data != null &&
                    data['player'] is Player &&
                    data['season'] is Season) {
                  return PlayerProfilePage(
                    player: data['player'] as Player,
                    currentSeason: data['season'] as Season,
                  );
                }
                return _RouteErrorView(
                  messageBuilder: (loc) =>
                      loc?.playerNotFound ?? 'Player not found',
                );
              },
            );
          },
        ),
      ],
    ),

    // ==================== AUTH & UTILITY ROUTES ====================

    TransitionGoRoute(
      path: '/settings',
      name: 'settings',
      builder: (context, state) => SettingsPage(team: null),
    ),

    TransitionGoRoute(
      path: '/import',
      name: 'import',
      builder: (context, state) => const DataImportPage(),
    ),

    // ==================== LEGACY URL REDIRECT ====================

    TransitionGoRoute(
      path: '/:databaseId',
      redirect: (context, state) {
        final databaseId = state.pathParameters['databaseId'];
        if (databaseId != null &&
            databaseId.length == 6 &&
            int.tryParse(databaseId) != null) {
          return '/team/$databaseId';
        }
        return null;
      },
    ),
  ],
);

/// Memoizes a route-level [Future] so parent rebuilds do not re-execute
/// database open or query calls.
class _RouteFutureLoader<T> extends StatefulWidget {
  final String cacheKey;
  final Future<T> Function() createFuture;
  final WidgetBuilder loading;
  final Widget Function(BuildContext context, Object error) onError;
  final Widget Function(BuildContext context, T? data) builder;

  const _RouteFutureLoader({
    required this.cacheKey,
    required this.createFuture,
    required this.loading,
    required this.onError,
    required this.builder,
  });

  @override
  State<_RouteFutureLoader<T>> createState() => _RouteFutureLoaderState<T>();
}

class _RouteFutureLoaderState<T> extends State<_RouteFutureLoader<T>> {
  late Future<T> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.createFuture();
  }

  @override
  void didUpdateWidget(covariant _RouteFutureLoader<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cacheKey != widget.cacheKey) {
      _future = widget.createFuture();
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<T>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return widget.loading(context);
        }
        if (snapshot.hasError) {
          return widget.onError(context, snapshot.error!);
        }
        return widget.builder(context, snapshot.data);
      },
    );
  }
}

class _RouteErrorView extends StatelessWidget {
  final String Function(AppLocalizations? loc) messageBuilder;

  const _RouteErrorView({required this.messageBuilder});

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(loc?.errorLoadingDatabase ?? 'Error')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.error_outline, size: 48, color: Colors.red),
              const SizedBox(height: 16),
              Text(
                messageBuilder(loc),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// Helper classes for transitions
class TransitionGoRoute extends GoRoute {
  TransitionGoRoute({
    required super.path,
    super.name,
    Widget Function(BuildContext, GoRouterState)? builder,
    super.routes = const <RouteBase>[],
    super.redirect,
  }) : super(
          pageBuilder: builder == null
              ? null
              : (context, state) => _buildPageWithTransition(
                    context: context,
                    state: state,
                    child: builder(context, state),
                  ),
        );
}

Page<dynamic> _buildPageWithTransition({
  required BuildContext context,
  required GoRouterState state,
  required Widget child,
}) {
  if (kIsWeb) {
    return CustomTransitionPage<void>(
      key: state.pageKey,
      child: child,
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        return FadeTransition(opacity: animation, child: child);
      },
      transitionDuration: const Duration(milliseconds: 500),
    );
  }
  return MaterialPage<void>(
    key: state.pageKey,
    child: child,
  );
}

Future<void> _openSharedDatabaseIfNeeded(String? databaseId) async {
  if (databaseId == null || databaseId == 'local') return;
  try {
    await DatabaseService.instance
        .openFromId(databaseId)
        .timeout(const Duration(seconds: 10));
  } catch (e) {
    debugPrint('Router: failed to open DB $databaseId: $e');
  }
}

Future<Season?> _openDatabaseAndLoadSeason(
    String? databaseId, int seasonId) async {
  await _openSharedDatabaseIfNeeded(databaseId);
  return _loadSeasonById(seasonId);
}

Future<Game?> _openDatabaseAndLoadGame(String? databaseId, int gameId) async {
  await _openSharedDatabaseIfNeeded(databaseId);
  final results = await DatabaseService.instance
      .query('Games', orderByChild: 'id', equalTo: gameId);
  if (results.isEmpty) return null;
  return Game.fromMap(results.first);
}

Future<Season?> _loadSeasonById(int seasonId) async {
  try {
    final results = await DatabaseService.instance
        .query('Seasons', orderByChild: 'id', equalTo: seasonId);
    if (results.isEmpty) return null;
    final season = Season.fromMap(results.first);
    await season.load();
    return season;
  } catch (e) {
    debugPrint('Router: Error loading season $seasonId: $e');
    return null;
  }
}

Future<Team?> _loadTeamByDatabaseId(String databaseId) async {
  try {
    if (databaseId != 'local') {
      final opened = await DatabaseService.instance.openFromId(databaseId);
      if (!opened) return null;
    }

    final teamResult =
        await DatabaseService.instance.query('Teams', orderByChild: 'id');
    if (teamResult.isEmpty) return null;

    var teamMap = teamResult.firstWhere(
      (t) => t['id'] == 1,
      orElse: () => teamResult.first,
    );

    final team = Team.fromMap(teamMap);

    final allSeasons =
        await DatabaseService.instance.query('Seasons', orderByChild: 'teamId');

    if (allSeasons.isNotEmpty) {
      final targetTeamId = allSeasons.first['teamId'];
      teamMap = teamResult.firstWhere(
        (t) => t['id'] == targetTeamId,
        orElse: () => teamResult.first,
      );
      return Team.fromMap(teamMap);
    }

    return team;
  } catch (e) {
    debugPrint('Router: Error loading team for $databaseId: $e');
    return null;
  }
}

Future<Map<String, dynamic>?> _loadPlayerAndSeason(
    int seasonId, int playerId, String? databaseId) async {
  try {
    if (databaseId != null) {
      final opened = await DatabaseService.instance.openFromId(databaseId);
      if (!opened) {
        throw Exception('Failed to open database: $databaseId');
      }
    }

    final season = await _loadSeasonById(seasonId);
    if (season == null) {
      throw Exception('Season not found: $seasonId');
    }

    Player? player;
    try {
      player = season.players.firstWhere((p) => p.id == playerId);
    } catch (_) {
      final playerResults = await DatabaseService.instance
          .query('Players', orderByChild: 'id', equalTo: playerId);
      if (playerResults.isEmpty) {
        throw Exception('Player not found: $playerId');
      }
      player = Player.fromMap(playerResults.first);
    }

    return {'season': season, 'player': player};
  } catch (e) {
    debugPrint('Error loading player and season: $e');
    rethrow;
  }
}

Future<Map<String, dynamic>?> _loadPlayerGlobal(
    int playerId, String? databaseId) async {
  try {
    if (databaseId != null) {
      final opened = await DatabaseService.instance.openFromId(databaseId);
      if (!opened) {
        throw Exception('Failed to open database: $databaseId');
      }
    }

    final playerResults = await DatabaseService.instance
        .query('Players', orderByChild: 'id', equalTo: playerId);

    if (playerResults.isEmpty) {
      throw Exception('Player not found: $playerId');
    }

    Player? mostRecentPlayer;
    int highestSeasonId = 0;

    for (final result in playerResults) {
      final player = Player.fromMap(result);
      if (player.seasonId > highestSeasonId) {
        highestSeasonId = player.seasonId;
        mostRecentPlayer = player;
      }
    }

    if (mostRecentPlayer == null) {
      throw Exception('Could not determine most recent season for player');
    }

    final season = await _loadSeasonById(mostRecentPlayer.seasonId);
    if (season == null) {
      throw Exception('Season not found: ${mostRecentPlayer.seasonId}');
    }

    return {'season': season, 'player': mostRecentPlayer};
  } catch (e) {
    debugPrint('Error loading player globally: $e');
    rethrow;
  }
}
