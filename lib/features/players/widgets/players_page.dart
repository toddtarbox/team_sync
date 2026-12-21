import 'package:universal_io/io.dart';
import 'dart:math';

import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:team_sync/l10n/app_localizations.dart';
import 'package:team_sync/features/players/models/player.dart';
import 'package:team_sync/features/seasons/models/season.dart';
import 'package:team_sync/core/services/database_service.dart';
import 'package:team_sync/core/services/subscription_service.dart';
import 'package:team_sync/core/utils/navigation_helper.dart';
import 'package:team_sync/core/widgets/breadcrumbs.dart';
import 'package:team_sync/core/widgets/common/skeleton_container.dart';
import 'package:team_sync/core/widgets/common/tappable_image.dart';
import 'package:team_sync/core/widgets/responsive_avatar.dart' as generic_avatar;
import 'package:team_sync/features/players/widgets/responsive_player_avatar.dart';
import 'package:team_sync/core/widgets/standard_appbar.dart';

class PlayersPage extends StatefulWidget {
  final Season season;
  const PlayersPage({super.key, required this.season});

  @override
  State<PlayersPage> createState() => _PlayersPageState();
}

class _PlayersPageState extends State<PlayersPage> {
  File? _imageFile;
  File? _actionPhotoFile; // For action photos (baseball card style)
  File? _headshotFile; // For headshot photos (stats and lineups)
  bool _isLoading = true;
  bool _loadError = false;

  @override
  void initState() {
    super.initState();
    _ensureSeasonLoaded();
  }

  Future<void> _ensureSeasonLoaded() async {
    try {
      // Try to access team - if it throws, it means it's not initialized
      final _ = widget.season.team;
      // Team is loaded
      setState(() {
        _isLoading = false;
      });
    } catch (e) {
      // Team not loaded yet, load the season first
      try {
        await widget.season.load();
        if (mounted) {
          setState(() {
            _isLoading = false;
          });
        }
      } catch (loadError) {
        if (mounted) {
          setState(() {
            _isLoading = false;
            _loadError = true;
          });
        }
      }
    }
  }

  int _calculateCrossAxisCount(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    if (width > 900) return 4; // Large screens/desktop
    if (width > 600) return 3; // Tablets
    return 2; // Phones
  }

  @override
  Widget build(BuildContext context) {
    if (_loadError) {
      return Scaffold(
        appBar: AppBar(title: Text(AppLocalizations.of(context)!.players)),
        body: const Center(
          child: Text('Error loading season data'),
        ),
      );
    }

    if (_isLoading) {
      return Scaffold(
        appBar: AppBar(title: Text(AppLocalizations.of(context)!.players)),
        body: _buildSkeletonGrid(context),
      );
    }

    return _buildContent(context);
  }

  Widget _buildContent(BuildContext context) {
    return Scaffold(
        appBar: buildStandardAppBar(
          context: context,
          team: widget.season.team,
          title: Text(AppLocalizations.of(context)!.players,
              style:
                  const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
        ),
        floatingActionButton: kIsWeb
            ? null
            : Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      widget.season.team.color1,
                      widget.season.team.color2
                    ],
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
                    _createPlayer();
                  },
                )),
        body: Column(
          children: [
            Breadcrumbs(
              items: buildTeamBreadcrumbs(
                databaseId: DatabaseService.instance.publicShareId ?? '',
                teamName: widget.season.team.fullName,
                seasonName: widget.season.name,
                seasonId: widget.season.id,
                additionalLabel: 'Players',
              ),
            ),
            Expanded(
              child: FutureBuilder<List<Player>>(
                future: Player.listFromTeamIdSeasonId(
                    widget.season.teamId, widget.season.id),
                builder: (BuildContext context,
                    AsyncSnapshot<List<Player>> snapshot) {
                  if (snapshot.hasData) {
                    final players = snapshot.data!;
                    players.sort((a, b) {
                      final af = a.firstName;
                      final bf = b.firstName;
                      return af.compareTo(bf);
                    });
                    return LayoutBuilder(
                      builder: (context, constraints) {
                        final crossAxisCount =
                            _calculateCrossAxisCount(context);
                        final totalSpacing =
                            (crossAxisCount - 1) * 16; // crossAxisSpacing
                        final totalPadding = 32; // 16 left + 16 right
                        final availableWidth =
                            constraints.maxWidth - totalPadding - totalSpacing;
                        final itemWidth = availableWidth / crossAxisCount;

                        return GridView.builder(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 16),
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: crossAxisCount,
                            childAspectRatio: itemWidth / (itemWidth / 0.85),
                            crossAxisSpacing: 16,
                            mainAxisSpacing: 16,
                          ),
                          itemCount: players.length,
                          itemBuilder: (context, index) {
                            final player = players[index];
                            return Dismissible(
                              key: Key(player.id.toString()),
                              direction: DismissDirection
                                  .startToEnd, // Only allow right to left swipe
                              dismissThresholds: const {
                                DismissDirection.startToEnd:
                                    0.5, // Require 50% swipe to trigger
                              },
                              background: Container(
                                alignment: Alignment.centerLeft,
                                padding: const EdgeInsets.only(left: 20),
                                decoration: BoxDecoration(
                                  color: Theme.of(context).colorScheme.error,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(
                                  Icons.delete,
                                  color: Theme.of(context).colorScheme.onError,
                                ),
                              ),
                              confirmDismiss: kIsWeb
                                  ? (_) => Future.value(false)
                                  : (_) {
                                      return showDialog<bool>(
                                        context: context,
                                        builder: (BuildContext context) {
                                          return AlertDialog(
                                            title: Text(
                                                AppLocalizations.of(context)!
                                                    .confirmDelete),
                                            content: Text(AppLocalizations.of(
                                                    context)!
                                                .areYouSureYouWantToDeleteThisPlayer),
                                            actions: [
                                              TextButton(
                                                child: Text(AppLocalizations.of(
                                                        context)!
                                                    .cancelButton),
                                                onPressed: () {
                                                  Navigator.pop(context, false);
                                                },
                                              ),
                                              TextButton(
                                                style: TextButton.styleFrom(
                                                  foregroundColor:
                                                      Theme.of(context)
                                                          .colorScheme
                                                          .error,
                                                ),
                                                child: Text(AppLocalizations.of(
                                                        context)!
                                                    .delete),
                                                onPressed: () {
                                                  Navigator.pop(context, true);
                                                },
                                              ),
                                            ],
                                          );
                                        },
                                      );
                                    },
                              onDismissed: (direction) {
                                setState(() {
                                  players
                                      .removeWhere((p) => p.id == player.id);
                                });
                                _deletePlayer(player);
                              },
                              child: GestureDetector(
                                onTap: () {
                                  final databaseId =
                                      DatabaseService.instance.publicShareId ??
                                          '0'; // Use fallback for local
                                  NavigationHelper.navigateTo(
                                    context,
                                    '/team/$databaseId/season/${widget.season.id}/players/${player.id}',
                                    extra: {
                                      'player': player,
                                      'season': widget.season
                                    },
                                  );
                                },
                                onLongPress: () => _editPlayer(player),
                                child: Card(
                                  elevation: 2,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Stack(
                                    children: [
                                      Center(
                                        child: Padding(
                                          padding: const EdgeInsets.all(12.0),
                                          child: Column(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              // Player avatar
                                              Flexible(
                                                flex: 3,
                                                child: ResponsivePlayerAvatar(
                                                  player: player,
                                                  avatarSize: 80,
                                                  season: widget.season,
                                                  useLatestImages: true,
                                                ),
                                              ),
                                              const SizedBox(height: 12),
                                              // Player name
                                              Flexible(
                                                flex: 2,
                                                child: Padding(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                          horizontal: 8),
                                                  child: Text(
                                                    player.displayName,
                                                    style: const TextStyle(
                                                      fontSize: 16,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                    ),
                                                    textAlign: TextAlign.center,
                                                    maxLines: 2,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(height: 8),
                                              // Player number
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 12,
                                                  vertical: 4,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: widget
                                                      .season.team.color1
                                                      .withValues(alpha: 0.1),
                                                  borderRadius:
                                                      BorderRadius.circular(12),
                                                ),
                                                child: Text(
                                                  player.displayNumbers,
                                                  style: TextStyle(
                                                    fontSize: 15,
                                                    fontWeight: FontWeight.w600,
                                                    color: widget
                                                        .season.team.color1,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      if (!kIsWeb)
                                        Positioned(
                                          top: 4,
                                          right: 4,
                                          child: IconButton(
                                            icon: Icon(
                                              Icons.delete_outline,
                                              size: 20,
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .error,
                                            ),
                                            tooltip:
                                                AppLocalizations.of(context)!
                                                    .delete,
                                            onPressed: () async {
                                              final confirmed =
                                                  await showDialog<bool>(
                                                context: context,
                                                builder: (BuildContext
                                                    dialogContext) {
                                                  return AlertDialog(
                                                    title: Text(
                                                        AppLocalizations.of(
                                                                dialogContext)!
                                                            .confirmDelete),
                                                    content: Text(AppLocalizations
                                                            .of(dialogContext)!
                                                        .areYouSureYouWantToDeleteThisPlayer),
                                                    actions: [
                                                      TextButton(
                                                        onPressed: () {
                                                          Navigator.pop(
                                                              dialogContext,
                                                              false);
                                                        },
                                                        child: Text(
                                                            AppLocalizations.of(
                                                                    dialogContext)!
                                                                .cancelButton),
                                                      ),
                                                      TextButton(
                                                        onPressed: () {
                                                          Navigator.pop(
                                                              dialogContext,
                                                              true);
                                                        },
                                                        style: TextButton
                                                            .styleFrom(
                                                          foregroundColor:
                                                              Theme.of(
                                                                      dialogContext)
                                                                  .colorScheme
                                                                  .error,
                                                        ),
                                                        child: Text(
                                                            AppLocalizations.of(
                                                                    dialogContext)!
                                                                .delete),
                                                      ),
                                                    ],
                                                  );
                                                },
                                              );

                                              if (confirmed == true) {
                                                await _deletePlayer(player);
                                                if (mounted) {
                                                  setState(() {});
                                                }
                                              }
                                            },
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        );
                      },
                    );
                  } else {
                    return _buildSkeletonGrid(context);
                  }
                },
              ),
            ),
          ],
        ));
  }

  Widget _buildSkeletonGrid(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final crossAxisCount = _calculateCrossAxisCount(context);
        final totalSpacing = (crossAxisCount - 1) * 16; // crossAxisSpacing
        final totalPadding = 32; // 16 left + 16 right
        final availableWidth =
            constraints.maxWidth - totalPadding - totalSpacing;
        final itemWidth = availableWidth / crossAxisCount;

        return GridView.builder(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            childAspectRatio: itemWidth / (itemWidth / 0.85),
            crossAxisSpacing: 16,
            mainAxisSpacing: 16,
          ),
          itemCount: 8, // Show 8 skeleton items
          itemBuilder: (context, index) {
            return Card(
              elevation: 2,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12.0),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Player avatar skeleton
                    Flexible(
                      flex: 3,
                      child: SkeletonContainer.circular(
                        size: 80,
                      ),
                    ),
                    const SizedBox(height: 12),
                    // Player name skeleton
                    Flexible(
                      flex: 2,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Column(
                          children: [
                            SkeletonContainer.rectangular(
                              width: 100,
                              height: 16,
                            ),
                            const SizedBox(height: 4),
                            SkeletonContainer.rectangular(
                              width: 60,
                              height: 16,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    // Player number skeleton Badge
                    SkeletonContainer.rectangular(
                      width: 40,
                      height: 24,
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _editPlayer(Player player) {
    late String playerName = player.displayName;
    late int playerNumber = player.number;
    late int? playerAwayNumber = player.awayNumber;
    _imageFile = null;
    _actionPhotoFile = null; // Reset action photo file
    _headshotFile = null; // Reset headshot file
    bool isSaving = false; // Local saving state for this dialog

    showModalBottomSheet<void>(
        context: context,
        builder: (context) {
          return StatefulBuilder(
              builder: (BuildContext context, StateSetter setModalState) {
            return Card(
                child: Padding(
                    padding: const EdgeInsets.all(50),
                    child: Column(children: [
                      Text(AppLocalizations.of(context)!.editPlayer),
                      const SizedBox(height: 16),
                      // Profile, Action Photo, and Headshot Row
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          // Profile Photo
                          Column(
                            children: [
                              InkWell(
                                onTap: kIsWeb
                                    ? null
                                    : () async {
                                        if (!SubscriptionService
                                            .instance.isSubscribed) {
                                          showDialog<void>(
                                            context: context,
                                            builder: (BuildContext context) {
                                              return AlertDialog(
                                                title: Text(AppLocalizations.of(
                                                        context)!
                                                    .proFeature),
                                                content: Text(AppLocalizations
                                                        .of(context)!
                                                    .playerProfilesProFeature),
                                                actions: [
                                                  TextButton(
                                                    child: Text(
                                                        AppLocalizations.of(
                                                                context)!
                                                            .cancelButton),
                                                    onPressed: () {
                                                      Navigator.pop(context);
                                                    },
                                                  ),
                                                  TextButton(
                                                    child: Text(
                                                        AppLocalizations.of(
                                                                context)!
                                                            .goPro),
                                                    onPressed: () async {
                                                      Navigator.pop(context);
                                                      await SubscriptionService
                                                          .instance
                                                          .purchaseSubscription();
                                                    },
                                                  ),
                                                ],
                                              );
                                            },
                                          );
                                          return;
                                        }
                                        final pickedFile = await ImagePicker()
                                            .pickImage(
                                                source: ImageSource.gallery);
                                        if (pickedFile != null) {
                                          setModalState(() {
                                            _imageFile = File(pickedFile.path);
                                          });
                                        }
                                      },
                                child: ResponsivePlayerAvatar(
                                    player: player,
                                    avatarSize: 56,
                                    season: widget.season,
                                    isEdit: true,
                                    useLatestImages: true),
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'Profile Photo',
                                style: TextStyle(
                                    fontSize: 12, fontWeight: FontWeight.w500),
                              ),
                            ],
                          ),
                          // Action Photo
                          Column(
                            children: [
                              InkWell(
                                onTap: kIsWeb
                                    ? null
                                    : () async {
                                        if (!SubscriptionService
                                            .instance.isSubscribed) {
                                          showDialog<void>(
                                            context: context,
                                            builder: (BuildContext context) {
                                              return AlertDialog(
                                                title: Text(AppLocalizations.of(
                                                        context)!
                                                    .proFeature),
                                                content: const Text(
                                                    'Action photos for player cards are a Pro feature!'),
                                                actions: [
                                                  TextButton(
                                                    child: Text(
                                                        AppLocalizations.of(
                                                                context)!
                                                            .cancelButton),
                                                    onPressed: () {
                                                      Navigator.pop(context);
                                                    },
                                                  ),
                                                  TextButton(
                                                    child: Text(
                                                        AppLocalizations.of(
                                                                context)!
                                                            .goPro),
                                                    onPressed: () async {
                                                      Navigator.pop(context);
                                                      await SubscriptionService
                                                          .instance
                                                          .purchaseSubscription();
                                                    },
                                                  ),
                                                ],
                                              );
                                            },
                                          );
                                          return;
                                        }
                                        final pickedFile = await ImagePicker()
                                            .pickImage(
                                                source: ImageSource.gallery);
                                        if (pickedFile != null) {
                                          setModalState(() {
                                            _actionPhotoFile =
                                                File(pickedFile.path);
                                          });
                                        }
                                      },
                                child: Container(
                                  width: 56,
                                  height: 56,
                                  decoration: BoxDecoration(
                                    color: Colors.grey[300],
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: widget.season.team.color1,
                                      width: 2,
                                    ),
                                  ),
                                  child: _actionPhotoFile != null
                                      ? ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(6),
                                          child: Image.file(
                                            _actionPhotoFile!,
                                            fit: BoxFit.cover,
                                          ),
                                        )
                                      : player.actionPhoto != null &&
                                              player.actionPhoto!.isNotEmpty
                                          ? player.actionPhoto!
                                                  .startsWith('http')
                                              ? TappableImage.network(
                                                  imageUrl: player.actionPhoto!,
                                                  fit: BoxFit.cover,
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                  heroTag:
                                                      'player_action_${player.id}',
                                                  errorWidget: const Icon(
                                                    Icons.photo_camera,
                                                    size: 28,
                                                    color: Colors.grey,
                                                  ),
                                                )
                                              : Image.file(
                                                  File(player.actionPhoto!),
                                                  fit: BoxFit.cover,
                                                  errorBuilder: (context, error,
                                                      stackTrace) {
                                                    return const Icon(
                                                      Icons.photo_camera,
                                                      size: 28,
                                                      color: Colors.grey,
                                                    );
                                                  },
                                                )
                                          : const Icon(
                                              Icons.photo_camera,
                                              size: 28,
                                              color: Colors.grey,
                                            ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'Action Photo',
                                style: TextStyle(
                                    fontSize: 12, fontWeight: FontWeight.w500),
                              ),
                              const Text(
                                '(for player cards)',
                                style:
                                    TextStyle(fontSize: 10, color: Colors.grey),
                              ),
                            ],
                          ),
                          // Headshot Photo
                          Column(
                            children: [
                              InkWell(
                                onTap: kIsWeb
                                    ? null
                                    : () async {
                                        if (!SubscriptionService
                                            .instance.isSubscribed) {
                                          showDialog<void>(
                                            context: context,
                                            builder: (BuildContext context) {
                                              return AlertDialog(
                                                title: Text(AppLocalizations.of(
                                                        context)!
                                                    .proFeature),
                                                content: const Text(
                                                    'Headshots for stats and lineups are a Pro feature!'),
                                                actions: [
                                                  TextButton(
                                                    child: Text(
                                                        AppLocalizations.of(
                                                                context)!
                                                            .cancelButton),
                                                    onPressed: () {
                                                      Navigator.pop(context);
                                                    },
                                                  ),
                                                  TextButton(
                                                    child: Text(
                                                        AppLocalizations.of(
                                                                context)!
                                                            .goPro),
                                                    onPressed: () async {
                                                      Navigator.pop(context);
                                                      await SubscriptionService
                                                          .instance
                                                          .purchaseSubscription();
                                                    },
                                                  ),
                                                ],
                                              );
                                            },
                                          );
                                          return;
                                        }
                                        final pickedFile = await ImagePicker()
                                            .pickImage(
                                                source: ImageSource.gallery);
                                        if (pickedFile != null) {
                                          setModalState(() {
                                            _headshotFile =
                                                File(pickedFile.path);
                                          });
                                        }
                                      },
                                child: Container(
                                  width: 56,
                                  height: 56,
                                  decoration: BoxDecoration(
                                    color: Colors.grey[300],
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: widget.season.team.color1,
                                      width: 2,
                                    ),
                                  ),
                                  child: _headshotFile != null
                                      ? ClipOval(
                                          child: Image.file(
                                            _headshotFile!,
                                            fit: BoxFit.cover,
                                          ),
                                        )
                                      : player.headshot != null &&
                                              player.headshot!.isNotEmpty
                                          ? player.headshot!.startsWith('http')
                                              ? ClipOval(
                                                  child: TappableImage.network(
                                                    imageUrl: player.headshot!,
                                                    fit: BoxFit.cover,
                                                    heroTag:
                                                        'player_headshot_${player.id}',
                                                    errorWidget: const Icon(
                                                      Icons.account_circle,
                                                      size: 28,
                                                      color: Colors.grey,
                                                    ),
                                                  ),
                                                )
                                              : ClipOval(
                                                  child: Image.file(
                                                    File(player.headshot!),
                                                    fit: BoxFit.cover,
                                                    errorBuilder: (context,
                                                        error, stackTrace) {
                                                      return const Icon(
                                                        Icons.account_circle,
                                                        size: 28,
                                                        color: Colors.grey,
                                                      );
                                                    },
                                                  ),
                                                )
                                          : const Icon(
                                              Icons.account_circle,
                                              size: 28,
                                              color: Colors.grey,
                                            ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'Headshot',
                                style: TextStyle(
                                    fontSize: 12, fontWeight: FontWeight.w500),
                              ),
                              const Text(
                                '(for stats/lineups)',
                                style:
                                    TextStyle(fontSize: 10, color: Colors.grey),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                          initialValue: playerName,
                          autofocus: true,
                          decoration: InputDecoration(
                              labelText:
                                  AppLocalizations.of(context)!.playerName),
                          onChanged: (name) => playerName = name),
                      TextFormField(
                          initialValue: playerNumber.toString(),
                          autofocus: true,
                          decoration: InputDecoration(
                              labelText:
                                  AppLocalizations.of(context)!.playerNumber),
                          onChanged: (number) =>
                              playerNumber = int.parse(number)),
                      TextFormField(
                          initialValue: playerAwayNumber?.toString() ?? '',
                          autofocus: false,
                          decoration: const InputDecoration(
                              labelText: 'Away Jersey Number (Optional)'),
                          onChanged: (number) =>
                              playerAwayNumber = int.tryParse(number)),
                      const SizedBox(height: 16),
                      // PIN Field with Generate Button
                      StatefulBuilder(
                        builder: (context, setFieldState) {
                          final pinController =
                              TextEditingController(text: player.editPin ?? '');
                          return Row(
                            children: [
                              Expanded(
                                child: TextFormField(
                                  controller: pinController,
                                  decoration: const InputDecoration(
                                    labelText: 'Player Edit PIN (4 digits)',
                                    hintText:
                                        'Optional PIN for web self-editing',
                                    helperText:
                                        'Allow player to edit their profile on web',
                                  ),
                                  keyboardType: TextInputType.number,
                                  maxLength: 4,
                                  onChanged: (pin) {
                                    player.editPin = pin.isEmpty ? null : pin;
                                  },
                                ),
                              ),
                              const SizedBox(width: 8),
                              Padding(
                                padding: const EdgeInsets.only(bottom: 24),
                                child: ElevatedButton.icon(
                                  onPressed: () {
                                    final random = Random();
                                    final pin = (random.nextInt(9000) + 1000)
                                        .toString();
                                    pinController.text = pin;
                                    player.editPin = pin;
                                    setFieldState(() {});
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text('Generated PIN: $pin'),
                                        duration: const Duration(seconds: 3),
                                      ),
                                    );
                                  },
                                  icon: const Icon(Icons.refresh, size: 18),
                                  label: const Text('Generate'),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                      const Spacer(),
                      TextButton(
                          onPressed: () {},
                          child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                                GestureDetector(
                                    onTap: isSaving
                                        ? null
                                        : () async {
                                            if (playerName.isNotEmpty &&
                                                !isSaving) {
                                              setModalState(() {
                                                isSaving = true;
                                              });

                                              try {
                                                String? imageUrl =
                                                    player.profileImage;
                                                String? actionPhotoUrl =
                                                    player.actionPhoto;
                                                String? headshotUrl =
                                                    player.headshot;

                                                // Handle profile image upload
                                                if (_imageFile != null) {
                                                  if (player.profileImage !=
                                                          null &&
                                                      player.profileImage!
                                                          .isNotEmpty) {
                                                    try {
                                                      await FirebaseStorage
                                                          .instance
                                                          .refFromURL(player
                                                              .profileImage!)
                                                          .delete();
                                                    } catch (e) {
                                                      // Image may not exist, so we can ignore.
                                                    }
                                                  }
                                                  final storageRef = FirebaseStorage
                                                      .instance
                                                      .ref()
                                                      .child(
                                                          'player_images/${DateTime.now().toIso8601String()}');
                                                  await storageRef
                                                      .putFile(_imageFile!);
                                                  imageUrl = await storageRef
                                                      .getDownloadURL();
                                                }

                                                // Handle action photo upload
                                                if (_actionPhotoFile != null) {
                                                  if (player.actionPhoto !=
                                                          null &&
                                                      player.actionPhoto!
                                                          .isNotEmpty) {
                                                    try {
                                                      await FirebaseStorage
                                                          .instance
                                                          .refFromURL(player
                                                              .actionPhoto!)
                                                          .delete();
                                                    } catch (e) {
                                                      // Image may not exist, so we can ignore.
                                                    }
                                                  }
                                                  final actionStorageRef =
                                                      FirebaseStorage.instance
                                                          .ref()
                                                          .child(
                                                              'player_action_photos/${DateTime.now().toIso8601String()}');
                                                  await actionStorageRef
                                                      .putFile(
                                                          _actionPhotoFile!);
                                                  actionPhotoUrl =
                                                      await actionStorageRef
                                                          .getDownloadURL();
                                                }

                                                // Handle headshot upload
                                                if (_headshotFile != null) {
                                                  if (player.headshot != null &&
                                                      player.headshot!
                                                          .isNotEmpty) {
                                                    try {
                                                      await FirebaseStorage
                                                          .instance
                                                          .refFromURL(
                                                              player.headshot!)
                                                          .delete();
                                                    } catch (e) {
                                                      // Image may not exist, so we can ignore.
                                                    }
                                                  }
                                                  final headshotStorageRef =
                                                      FirebaseStorage.instance
                                                          .ref()
                                                          .child(
                                                              'player_headshots/${DateTime.now().toIso8601String()}');
                                                  await headshotStorageRef
                                                      .putFile(_headshotFile!);
                                                  headshotUrl =
                                                      await headshotStorageRef
                                                          .getDownloadURL();
                                                }

                                                final nameParts =
                                                    playerName.split(' ');
                                                final firstName =
                                                    nameParts.first;
                                                final lastName =
                                                    nameParts.length > 1
                                                        ? nameParts.last
                                                        : '';

                                                // Safe RTDB update: locate child key(s) for this player id + seasonId
                                                final candidates =
                                                    await DatabaseService
                                                        .instance
                                                        .query('Players',
                                                            orderByChild: 'id',
                                                            equalTo: player.id);
                                                for (final c in candidates) {
                                                  if (c['seasonId'] ==
                                                      widget.season.id) {
                                                    final k =
                                                        c['_key']?.toString();
                                                    if (k != null) {
                                                      await DatabaseService
                                                          .instance
                                                          .update(
                                                              'Players',
                                                              {
                                                                'firstName':
                                                                    firstName,
                                                                'lastName':
                                                                    lastName,
                                                                'number':
                                                                    playerNumber,
                                                                'awayNumber':
                                                                    playerAwayNumber,
                                                                'profileImage':
                                                                    imageUrl,
                                                                'actionPhoto':
                                                                    actionPhotoUrl,
                                                                'headshot':
                                                                    headshotUrl,
                                                                'editPin': player
                                                                    .editPin,
                                                              },
                                                              key: k);
                                                    }
                                                  }
                                                }

                                                if (context.mounted) {
                                                  setState(() {});
                                                  Navigator.pop(context);
                                                }
                                              } catch (e) {
                                                setModalState(() {
                                                  isSaving = false;
                                                });
                                                if (context.mounted) {
                                                  ScaffoldMessenger.of(context)
                                                      .showSnackBar(
                                                    SnackBar(
                                                      content: Text(
                                                          'Error saving player: $e'),
                                                      backgroundColor:
                                                          Colors.red,
                                                    ),
                                                  );
                                                }
                                              }
                                            }
                                          },
                                    child: isSaving
                                        ? const SizedBox(
                                            width: 20,
                                            height: 20,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : Text(
                                            AppLocalizations.of(context)!.save,
                                            style:
                                                const TextStyle(fontSize: 20))),
                                GestureDetector(
                                    onTap: isSaving
                                        ? null
                                        : () async {
                                            final confirmed =
                                                await showDialog<bool>(
                                              context: context,
                                              builder: (BuildContext
                                                  dialogContext) {
                                                return AlertDialog(
                                                  title: Text(
                                                      AppLocalizations.of(
                                                              dialogContext)!
                                                          .confirmDelete),
                                                  content: Text(AppLocalizations
                                                          .of(dialogContext)!
                                                      .areYouSureYouWantToDeleteThisPlayer),
                                                  actions: [
                                                    TextButton(
                                                      onPressed: () {
                                                        Navigator.pop(
                                                            dialogContext,
                                                            false);
                                                      },
                                                      child: Text(
                                                          AppLocalizations.of(
                                                                  dialogContext)!
                                                              .cancelButton),
                                                    ),
                                                    TextButton(
                                                      onPressed: () {
                                                        Navigator.pop(
                                                            dialogContext,
                                                            true);
                                                      },
                                                      style:
                                                          TextButton.styleFrom(
                                                        foregroundColor:
                                                            Theme.of(
                                                                    dialogContext)
                                                                .colorScheme
                                                                .error,
                                                      ),
                                                      child: Text(
                                                          AppLocalizations.of(
                                                                  dialogContext)!
                                                              .delete),
                                                    ),
                                                  ],
                                                );
                                              },
                                            );

                                            if (confirmed == true && !isSaving) {
                                              setModalState(() {
                                                isSaving = true;
                                              });

                                              try {
                                                await _deletePlayer(player);
                                                if (context.mounted) {
                                                  setState(() {});
                                                  Navigator.pop(context);
                                                }
                                              } catch (e) {
                                                setModalState(() {
                                                  isSaving = false;
                                                });
                                                if (context.mounted) {
                                                  ScaffoldMessenger.of(context)
                                                      .showSnackBar(
                                                    SnackBar(
                                                      content: Text(
                                                          'Error deleting player: $e'),
                                                      backgroundColor:
                                                          Colors.red,
                                                    ),
                                                  );
                                                }
                                              }
                                            }
                                          },
                                    child: Text(
                                        AppLocalizations.of(context)!.delete,
                                        style: TextStyle(
                                            fontSize: 20,
                                            color: Theme.of(context)
                                                .colorScheme
                                                .error))),
                                GestureDetector(
                                    child: Text(
                                        AppLocalizations.of(context)!
                                            .cancelButton,
                                        style: const TextStyle(fontSize: 20)),
                                    onTap: () {
                                      Navigator.pop(context);
                                    })
                              ]))
                    ])));
          });
        });
  }

  Future<void> _deletePlayer(Player player) async {
    if (player.profileImage != null && player.profileImage!.isNotEmpty) {
      try {
        await FirebaseStorage.instance.refFromURL(player.profileImage!).delete();
      } catch (_) {}
    }
    if (player.actionPhoto != null && player.actionPhoto!.isNotEmpty) {
      try {
        await FirebaseStorage.instance.refFromURL(player.actionPhoto!).delete();
      } catch (_) {}
    }
    if (player.headshot != null && player.headshot!.isNotEmpty) {
      try {
        await FirebaseStorage.instance.refFromURL(player.headshot!).delete();
      } catch (_) {}
    }

    final candidates = await DatabaseService.instance
        .query('Players', orderByChild: 'id', equalTo: player.id);
    for (final c in candidates) {
      if (c['seasonId'] == widget.season.id) {
        final k = c['_key']?.toString();
        if (k != null) {
          await DatabaseService.instance.delete('Players', key: k);
        }
      }
    }
    widget.season.players.removeWhere((p) => p.id == player.id);
    if (mounted) {
      setState(() {});
    }
  }

  void _createPlayer() {
    String playerName = '';
    int playerNumber = -1;
    int? playerAwayNumber;
    String? playerPin;
    final pinController = TextEditingController();
    _imageFile = null;
    _actionPhotoFile = null; // Reset action photo file
    bool isSaving = false; // Local saving state for this dialog

    showModalBottomSheet<void>(
        context: context,
        builder: (context) {
          return StatefulBuilder(
              builder: (BuildContext context, StateSetter setModalState) {
            return Card(
                child: Padding(
                    padding: const EdgeInsets.all(50),
                    child: Column(children: [
                      Text(AppLocalizations.of(context)!.newPlayer),
                      GestureDetector(
                        onTap: () async {
                          final pickedFile = await ImagePicker()
                              .pickImage(source: ImageSource.gallery);
                          if (pickedFile != null) {
                            setModalState(() {
                              _imageFile = File(pickedFile.path);
                            });
                          }
                        },
                        child: generic_avatar.ResponsiveAvatar(
                          backgroundImage: _imageFile != null
                              ? FileImage(_imageFile!)
                              : null,
                          initials: '',
                        ),
                      ),
                      TextField(
                          autofocus: true,
                          decoration: InputDecoration(
                              labelText:
                                  AppLocalizations.of(context)!.playerName),
                          onChanged: (name) => playerName = name),
                      TextField(
                          autofocus: true,
                          decoration: InputDecoration(
                              labelText:
                                  AppLocalizations.of(context)!.playerNumber),
                          onChanged: (number) =>
                              playerNumber = int.tryParse(number) ?? -1),
                      TextField(
                          autofocus: false,
                          decoration: const InputDecoration(
                              labelText: 'Away Jersey Number (Optional)'),
                          onChanged: (number) =>
                              playerAwayNumber = int.tryParse(number)),
                      const SizedBox(height: 16),
                      // PIN Field with Generate Button
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                                controller: pinController,
                                decoration: const InputDecoration(
                                  labelText: 'Player Edit PIN (4 digits)',
                                  hintText: 'Optional PIN for web self-editing',
                                ),
                                keyboardType: TextInputType.number,
                                maxLength: 4,
                                onChanged: (pin) =>
                                    playerPin = pin.isEmpty ? null : pin),
                          ),
                          const SizedBox(width: 8),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 24),
                            child: ElevatedButton.icon(
                              onPressed: () {
                                final random = Random();
                                final pin =
                                    (random.nextInt(9000) + 1000).toString();
                                pinController.text = pin;
                                playerPin = pin;
                                setModalState(() {});
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text('Generated PIN: $pin'),
                                    duration: const Duration(seconds: 3),
                                  ),
                                );
                              },
                              icon: const Icon(Icons.refresh, size: 18),
                              label: const Text('Generate'),
                            ),
                          ),
                        ],
                      ),
                      const Spacer(),
                      TextButton(
                          onPressed: () {},
                          child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                                GestureDetector(
                                    onTap: isSaving
                                        ? null
                                        : () async {
                                            if (playerName.isNotEmpty &&
                                                !isSaving) {
                                              setModalState(() {
                                                isSaving = true;
                                              });

                                              try {
                                                // Check for existing players with the same name
                                                final nameParts =
                                                    playerName.split(' ');
                                                final firstName =
                                                    nameParts.first;
                                                final lastName =
                                                    nameParts.length > 1
                                                        ? nameParts.last
                                                        : '';

                                                // Query all players in this team
                                                final allPlayers =
                                                    await DatabaseService
                                                        .instance
                                                        .query('Players',
                                                            orderByChild:
                                                                'teamId',
                                                            equalTo: widget
                                                                .season.teamId);

                                                // Check for duplicates
                                                final existingFirst =
                                                    firstName.toLowerCase();
                                                final existingLast =
                                                    lastName.toLowerCase();

                                                final duplicatesInCurrentSeason =
                                                    allPlayers.where((p) {
                                                  if (p['seasonId'] !=
                                                      widget.season.id) {
                                                    return false;
                                                  }
                                                  return (p['firstName'] ?? '')
                                                              .toString()
                                                              .toLowerCase() ==
                                                          existingFirst &&
                                                      (p['lastName'] ?? '')
                                                              .toString()
                                                              .toLowerCase() ==
                                                          existingLast;
                                                }).toList();

                                                final duplicatesInPastSeasons =
                                                    allPlayers.where((p) {
                                                  if (p['seasonId'] ==
                                                      widget.season.id) {
                                                    return false;
                                                  }
                                                  return (p['firstName'] ?? '')
                                                              .toString()
                                                              .toLowerCase() ==
                                                          existingFirst &&
                                                      (p['lastName'] ?? '')
                                                              .toString()
                                                              .toLowerCase() ==
                                                          existingLast;
                                                }).toList();

                                                bool useExistingPlayer = false;
                                                Map<dynamic, dynamic>?
                                                    existingPlayer;

                                                if (duplicatesInCurrentSeason
                                                    .isNotEmpty) {
                                                  if (!context.mounted) return;
                                                  // Show confirmation dialog for duplicates in the current season
                                                  final shouldContinue =
                                                      await showDialog<bool>(
                                                    context: context,
                                                    builder: (BuildContext
                                                        dialogContext) {
                                                      return AlertDialog(
                                                        title: const Text(
                                                            'Duplicate Player Name'),
                                                        content: Text(
                                                          'A player named "$playerName" already exists in this season. Are you sure you want to create another player with the same name?',
                                                        ),
                                                        actions: [
                                                          TextButton(
                                                            child: Text(
                                                                AppLocalizations.of(
                                                                        context)!
                                                                    .cancelButton),
                                                            onPressed: () {
                                                              Navigator.pop(
                                                                  dialogContext,
                                                                  false);
                                                            },
                                                          ),
                                                          TextButton(
                                                            child: const Text(
                                                                'Create Anyway'),
                                                            onPressed: () {
                                                              Navigator.pop(
                                                                  dialogContext,
                                                                  true);
                                                            },
                                                          ),
                                                        ],
                                                      );
                                                    },
                                                  );

                                                  if (shouldContinue != true) {
                                                    setModalState(() {
                                                      isSaving = false;
                                                    });
                                                    return; // User cancelled
                                                  }
                                                } else if (duplicatesInPastSeasons
                                                    .isNotEmpty) {
                                                  if (!context.mounted) return;

                                                  // Find the most recent record of this player
                                                  duplicatesInPastSeasons
                                                      .sort((a, b) {
                                                    int aSeason = a['seasonId']
                                                            is int
                                                        ? a['seasonId'] as int
                                                        : int.tryParse(a[
                                                                        'seasonId']
                                                                    ?.toString() ??
                                                                '0') ??
                                                            0;
                                                    int bSeason = b['seasonId']
                                                            is int
                                                        ? b['seasonId'] as int
                                                        : int.tryParse(b[
                                                                        'seasonId']
                                                                    ?.toString() ??
                                                                '0') ??
                                                            0;
                                                    return bSeason
                                                        .compareTo(aSeason);
                                                  });
                                                  existingPlayer =
                                                      duplicatesInPastSeasons
                                                          .first;

                                                  final action =
                                                      await showDialog<String>(
                                                    context: context,
                                                    builder: (BuildContext
                                                        dialogContext) {
                                                      return AlertDialog(
                                                        title: const Text(
                                                            'Existing Player Found'),
                                                        content: Text(
                                                            'A player named "$playerName" was found in a previous season. Would you like to add the existing player to this season, or create a brand new player?'),
                                                        actions: [
                                                          TextButton(
                                                            child: Text(
                                                                AppLocalizations.of(
                                                                        context)!
                                                                    .cancelButton),
                                                            onPressed: () =>
                                                                Navigator.pop(
                                                                    dialogContext,
                                                                    'cancel'),
                                                          ),
                                                          TextButton(
                                                            child: const Text(
                                                                'Create New'),
                                                            onPressed: () =>
                                                                Navigator.pop(
                                                                    dialogContext,
                                                                    'new'),
                                                          ),
                                                          TextButton(
                                                            child: const Text(
                                                                'Add Existing'),
                                                            onPressed: () =>
                                                                Navigator.pop(
                                                                    dialogContext,
                                                                    'existing'),
                                                          ),
                                                        ],
                                                      );
                                                    },
                                                  );

                                                  if (action == 'cancel' ||
                                                      action == null) {
                                                    setModalState(() {
                                                      isSaving = false;
                                                    });
                                                    return;
                                                  } else if (action ==
                                                      'existing') {
                                                    useExistingPlayer = true;
                                                  }
                                                }

                                                // Proceed with creating the player
                                                String? imageUrl;
                                                if (_imageFile != null) {
                                                  final storageRef = FirebaseStorage
                                                      .instance
                                                      .ref()
                                                      .child(
                                                          'player_images/${DateTime.now().toIso8601String()}');
                                                  await storageRef
                                                      .putFile(_imageFile!);
                                                  imageUrl = await storageRef
                                                      .getDownloadURL();
                                                } else if (useExistingPlayer &&
                                                    existingPlayer != null) {
                                                  imageUrl = existingPlayer[
                                                          'profileImage']
                                                      ?.toString();
                                                }

                                                int newPlayerId = DateTime.now()
                                                    .millisecondsSinceEpoch;
                                                if (useExistingPlayer &&
                                                    existingPlayer != null) {
                                                  newPlayerId = existingPlayer[
                                                          'id'] is int
                                                      ? existingPlayer['id']
                                                          as int
                                                      : int.tryParse(existingPlayer[
                                                                      'id']
                                                                  ?.toString() ??
                                                              '') ??
                                                          newPlayerId;
                                                }

                                                Player newPlayer = Player(
                                                  id: newPlayerId,
                                                  teamId: widget.season.teamId,
                                                  seasonId: widget.season.id,
                                                  firstName: firstName,
                                                  lastName: lastName,
                                                  number: (useExistingPlayer &&
                                                          existingPlayer !=
                                                              null &&
                                                          playerNumber == -1)
                                                      ? (existingPlayer[
                                                              'number'] is int
                                                          ? existingPlayer[
                                                                  'number']
                                                              as int
                                                          : int.tryParse(existingPlayer[
                                                                          'number']
                                                                      ?.toString() ??
                                                                  '0') ??
                                                              0)
                                                      : (playerNumber == -1
                                                          ? 0
                                                          : playerNumber),
                                                  awayNumber: (useExistingPlayer &&
                                                          existingPlayer !=
                                                              null &&
                                                          playerAwayNumber == null)
                                                      ? (existingPlayer['awayNumber'] is int 
                                                          ? existingPlayer['awayNumber'] as int
                                                          : int.tryParse(existingPlayer['awayNumber']?.toString() ?? ''))
                                                      : playerAwayNumber,
                                                  profileImage: imageUrl,
                                                  actionPhoto:
                                                      useExistingPlayer &&
                                                              existingPlayer !=
                                                                  null
                                                          ? existingPlayer[
                                                                  'actionPhoto']
                                                              ?.toString()
                                                          : null,
                                                  headshot: useExistingPlayer &&
                                                          existingPlayer != null
                                                      ? existingPlayer[
                                                              'headshot']
                                                          ?.toString()
                                                      : null,
                                                  editPin: playerPin ??
                                                      (useExistingPlayer &&
                                                              existingPlayer !=
                                                                  null
                                                          ? existingPlayer[
                                                                  'editPin']
                                                              ?.toString()
                                                          : null),
                                                );

                                                await DatabaseService.instance
                                                    .insert('Players',
                                                        newPlayer.toMap());

                                                if (context.mounted) {
                                                  setState(() {});
                                                  Navigator.pop(context);
                                                }
                                              } catch (e) {
                                                setModalState(() {
                                                  isSaving = false;
                                                });
                                                if (context.mounted) {
                                                  ScaffoldMessenger.of(context)
                                                      .showSnackBar(
                                                    SnackBar(
                                                      content: Text(
                                                          'Error creating player: $e'),
                                                      backgroundColor:
                                                          Colors.red,
                                                    ),
                                                  );
                                                }
                                              }
                                            }
                                          },
                                    child: isSaving
                                        ? const SizedBox(
                                            width: 20,
                                            height: 20,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : Text(
                                            AppLocalizations.of(context)!.save,
                                            style:
                                                const TextStyle(fontSize: 20))),
                                GestureDetector(
                                    child: Text(
                                        AppLocalizations.of(context)!
                                            .cancelButton,
                                        style: const TextStyle(fontSize: 20)),
                                    onTap: () {
                                      Navigator.pop(context);
                                    })
                              ]))
                    ])));
          });
        });
  }
}
