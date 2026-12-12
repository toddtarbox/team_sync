import 'package:eventify/eventify.dart' as eventify;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:team_sync/core/services/event_service.dart';
import 'package:team_sync/core/widgets/responsive_avatar.dart';
import 'package:team_sync/features/games/models/game.dart';
import 'package:team_sync/features/players/models/player.dart';
import 'package:team_sync/features/seasons/models/season.dart';
import 'package:team_sync/features/teams/models/team.dart';

/// Payload emitted when a quick soccer event is logged from [SoccerQuickEventBar].
class QuickSoccerEventPayload {
  final Team team;
  final Player? player;
  final Player? assistPlayer;
  final String eventType;
  final int eventData;
  final int eventMinute;
  final int? periodOverride;
  final String label;

  const QuickSoccerEventPayload({
    required this.team,
    required this.eventType,
    required this.eventData,
    required this.label,
    this.player,
    this.assistPlayer,
    this.eventMinute = -1,
    this.periodOverride,
  });
}

class SoccerQuickStatOption {
  final String id;
  final String shortLabel;
  final String wideLabel;
  final String fullLabel;
  final String eventType;
  final int eventData;
  final IconData icon;
  final Color color;
  final bool isFilled;
  final bool promptsAssist;
  final bool supportsOwnGoal;
  final bool supportsMinute;

  const SoccerQuickStatOption({
    required this.id,
    required this.shortLabel,
    required this.wideLabel,
    required this.fullLabel,
    required this.eventType,
    required this.eventData,
    required this.icon,
    required this.color,
    this.isFilled = false,
    this.promptsAssist = false,
    this.supportsOwnGoal = false,
    this.supportsMinute = false,
  });
}

class _PlayerSelectionResult {
  final bool committed;
  final Player? player;
  final Player? assistPlayer;
  final int eventMinute;

  const _PlayerSelectionResult({
    required this.committed,
    this.player,
    this.assistPlayer,
    this.eventMinute = -1,
  });
}

/// Collapsible inline quick-stat bar for logging soccer events in 1 tap (for opponents
/// or team stats) or with a fast jersey-grid picker (for the user's own team).
class SoccerQuickEventBar extends StatefulWidget {
  final Game game;
  final Season season;
  final ValueChanged<QuickSoccerEventPayload> onQuickEvent;
  final VoidCallback? onAdvancePeriod;
  final bool? initiallyExpanded;

  const SoccerQuickEventBar({
    super.key,
    required this.game,
    required this.season,
    required this.onQuickEvent,
    this.onAdvancePeriod,
    this.initiallyExpanded,
  });

  static const List<SoccerQuickStatOption> shotOptions = [
    SoccerQuickStatOption(
      id: 'goal',
      shortLabel: 'Goal',
      wideLabel: '+Goal',
      fullLabel: 'Goal',
      eventType: 'Shot',
      eventData: 0, // ShotResult.goal.index
      icon: Icons.sports_soccer,
      color: Color(0xFF2E7D32),
      isFilled: true,
      promptsAssist: true,
      supportsOwnGoal: true,
      supportsMinute: true,
    ),
    SoccerQuickStatOption(
      id: 'pk_goal',
      shortLabel: 'PK Goal',
      wideLabel: 'PK Goal',
      fullLabel: 'Penalty Kick Goal',
      eventType: 'PenaltyKick',
      eventData: 0, // ShotResult.goal.index
      icon: Icons.sports_score,
      color: Color(0xFF1B5E20),
      isFilled: true,
      supportsMinute: true,
    ),
    SoccerQuickStatOption(
      id: 'shot_saved',
      shortLabel: 'Saved',
      wideLabel: 'Shot Saved',
      fullLabel: 'Shot - Saved',
      eventType: 'Shot',
      eventData: 1, // ShotResult.onTargetSave.index
      icon: Icons.pan_tool_alt_outlined,
      color: Color(0xFF1565C0),
    ),
    SoccerQuickStatOption(
      id: 'shot_off',
      shortLabel: 'Off Tgt',
      wideLabel: 'Off Target',
      fullLabel: 'Shot - Off Target',
      eventType: 'Shot',
      eventData: 3, // ShotResult.offTarget.index
      icon: Icons.highlight_off,
      color: Color(0xFFC62828),
    ),
    SoccerQuickStatOption(
      id: 'shot_blk',
      shortLabel: 'Blocked',
      wideLabel: 'Shot Blocked',
      fullLabel: 'Shot - Blocked',
      eventType: 'Shot',
      eventData: 4, // ShotResult.onTargetBlock.index
      icon: Icons.shield_outlined,
      color: Color(0xFF6A1B9A),
    ),
    SoccerQuickStatOption(
      id: 'shot_post',
      shortLabel: 'Post',
      wideLabel: 'Off Post',
      fullLabel: 'Shot - Post',
      eventType: 'Shot',
      eventData: 2, // ShotResult.offTargetPost.index
      icon: Icons.vertical_align_top_rounded,
      color: Color(0xFFEF6C00),
    ),
  ];

  static const List<SoccerQuickStatOption> otherOptions = [
    SoccerQuickStatOption(
      id: 'save',
      shortLabel: 'Save',
      wideLabel: 'Save',
      fullLabel: 'Save',
      eventType: 'Save',
      eventData: 0,
      icon: Icons.back_hand_outlined,
      color: Color(0xFF1565C0),
    ),
    SoccerQuickStatOption(
      id: 'assist',
      shortLabel: 'Ast',
      wideLabel: 'Assist',
      fullLabel: 'Assist',
      eventType: 'Assist',
      eventData: 0,
      icon: Icons.handshake_outlined,
      color: Color(0xFF00695C),
    ),
    SoccerQuickStatOption(
      id: 'corner',
      shortLabel: 'Corner',
      wideLabel: 'Corner',
      fullLabel: 'Corner kick',
      eventType: 'Corner',
      eventData: 0,
      icon: Icons.flag_outlined,
      color: Color(0xFF283593),
    ),
    SoccerQuickStatOption(
      id: 'offsides',
      shortLabel: 'Offside',
      wideLabel: 'Offsides',
      fullLabel: 'Offsides',
      eventType: 'Offsides',
      eventData: 0,
      icon: Icons.outlined_flag_rounded,
      color: Color(0xFF00838F),
    ),
    SoccerQuickStatOption(
      id: 'foul',
      shortLabel: 'Foul',
      wideLabel: 'Foul',
      fullLabel: 'Foul',
      eventType: 'Foul',
      eventData: 0,
      icon: Icons.front_hand_outlined,
      color: Color(0xFFD84315),
    ),
    SoccerQuickStatOption(
      id: 'yellow_card',
      shortLabel: 'Yellow',
      wideLabel: 'Yellow Card',
      fullLabel: 'Yellow Card',
      eventType: 'Card',
      eventData: 0,
      icon: Icons.style_outlined,
      color: Color(0xFFF57F17),
    ),
    SoccerQuickStatOption(
      id: 'red_card',
      shortLabel: 'Red',
      wideLabel: 'Red Card',
      fullLabel: 'Red Card',
      eventType: 'Card',
      eventData: 2,
      icon: Icons.style_rounded,
      color: Color(0xFFB71C1C),
    ),
  ];

  @override
  State<SoccerQuickEventBar> createState() => _SoccerQuickEventBarState();
}

class _SoccerQuickEventBarState extends State<SoccerQuickEventBar> {
  bool _isOpponentSelected = false;
  bool? _isExpanded;
  int? _periodOverride;
  late GameStatus _lastObservedStatus;
  List<Player> _myTeamPlayers = [];
  bool _loadedPlayersFromDb = false;
  eventify.Listener? _eventListener;

  Team get _myTeam {
    if (widget.game.homeTeam.id == widget.season.teamId) {
      return widget.game.homeTeam;
    }
    if (widget.game.awayTeam.id == widget.season.teamId) {
      return widget.game.awayTeam;
    }
    return widget.game.homeTeam;
  }

  Team get _opponentTeam {
    return _myTeam.id == widget.game.homeTeam.id
        ? widget.game.awayTeam
        : widget.game.homeTeam;
  }

  Team get _activeTeam => _isOpponentSelected ? _opponentTeam : _myTeam;

  @override
  void initState() {
    super.initState();
    _lastObservedStatus = widget.game.gameStatus;
    _syncRosterFromSeason();

    _eventListener =
        EventService().eventEmitter.on('eventCreated', null, (event, _) {
      if (!mounted) return;
      setState(() {
        if (widget.game.gameStatus != _lastObservedStatus) {
          _lastObservedStatus = widget.game.gameStatus;
          _periodOverride = null;
        }
      });
    });
  }

  @override
  void didUpdateWidget(SoccerQuickEventBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.game.id != widget.game.id ||
        oldWidget.season.id != widget.season.id) {
      _periodOverride = null;
      _loadedPlayersFromDb = false;
      _lastObservedStatus = widget.game.gameStatus;
      _syncRosterFromSeason();
    } else if (widget.game.gameStatus != _lastObservedStatus) {
      _lastObservedStatus = widget.game.gameStatus;
      _periodOverride = null;
    }
  }

  @override
  void dispose() {
    _eventListener?.cancel();
    super.dispose();
  }

  void _syncRosterFromSeason() {
    final matching = widget.season.players
        .where((p) => p.teamId == _myTeam.id && p.id >= 0)
        .toList();
    _myTeamPlayers = _sortPlayers(matching);
  }

  List<Player> _sortPlayers(List<Player> players) {
    final copy = List<Player>.from(players);
    copy.sort((a, b) {
      final aValid = a.number >= 0;
      final bValid = b.number >= 0;
      if (aValid && bValid) {
        final cmp = a.number.compareTo(b.number);
        if (cmp != 0) return cmp;
      } else if (aValid != bValid) {
        return aValid ? -1 : 1;
      }
      return a.displayName.compareTo(b.displayName);
    });
    return copy;
  }

  Future<List<Player>> _ensureMyTeamPlayers() async {
    if (_myTeamPlayers.isNotEmpty) {
      return _myTeamPlayers;
    }
    if (_loadedPlayersFromDb) {
      return _myTeamPlayers;
    }
    _loadedPlayersFromDb = true;
    try {
      final fetched = await Player.listFromTeamIdSeasonId(
        _myTeam.id,
        widget.season.id,
      );
      if (mounted) {
        setState(() {
          _myTeamPlayers =
              _sortPlayers(fetched.where((p) => p.id >= 0).toList());
        });
      }
    } catch (_) {
      // Ignore DB lookup errors in offline/test contexts
    }
    return _myTeamPlayers;
  }

  int _effectivePeriodIndex() {
    if (_periodOverride != null) {
      return _periodOverride!;
    }
    final idx = widget.game.gameStatus.index;
    if (idx <= 2) return 1; // Not Started / 1st Half / Halftime -> 1H
    if (idx <= 4 || idx == 9) return 3; // 2nd Half / OT Not Started / Final -> 2H
    if (idx <= 6) return 5; // 1st OT / OT Halftime -> OT1
    if (idx == 7 || idx == 10) return 7; // 2nd OT / Final OT -> OT2
    return 8; // Shootout / Final PKs -> PK
  }

  String _periodPillLabel() {
    if (_periodOverride != null) {
      return _shortPeriodName(_periodOverride!);
    }
    switch (widget.game.gameStatus) {
      case GameStatus.notStarted:
        return 'Start 1H';
      case GameStatus.firstHalf:
        return '1H';
      case GameStatus.halftime:
        return 'Next: 2H';
      case GameStatus.secondHalf:
        return '2H';
      case GameStatus.overtimeNotStarted:
        return 'Next: OT1';
      case GameStatus.firstHalfOvertime:
        return 'OT1';
      case GameStatus.overtimeHalftime:
        return 'Next: OT2';
      case GameStatus.secondHalfOvertime:
        return 'OT2';
      case GameStatus.shootout:
        return 'PK';
      case GameStatus.gameFinal:
        return '2H';
      case GameStatus.gameFinalOT:
        return 'OT2';
      case GameStatus.gameFinalPKs:
        return 'PK';
    }
  }

  String _targetPeriodDisplayForModal() {
    if (_periodOverride != null) {
      return _shortPeriodName(_periodOverride!);
    }
    switch (widget.game.gameStatus) {
      case GameStatus.notStarted:
      case GameStatus.firstHalf:
        return '1H';
      case GameStatus.halftime:
      case GameStatus.secondHalf:
      case GameStatus.gameFinal:
        return '2H';
      case GameStatus.overtimeNotStarted:
      case GameStatus.firstHalfOvertime:
        return 'OT1';
      case GameStatus.overtimeHalftime:
      case GameStatus.secondHalfOvertime:
      case GameStatus.gameFinalOT:
        return 'OT2';
      case GameStatus.shootout:
      case GameStatus.gameFinalPKs:
        return 'PK';
    }
  }

  String _shortPeriodName(int period) {
    switch (period) {
      case 1:
        return '1H';
      case 3:
        return '2H';
      case 5:
        return 'OT1';
      case 7:
        return 'OT2';
      case 8:
        return 'PK';
      default:
        return '1H';
    }
  }

  Future<void> _onStatButtonTapped(SoccerQuickStatOption option) async {
    final team = _activeTeam;

    // Opponent events save without player assignment; goals still allow entering the minute.
    if (_isOpponentSelected || team.id != widget.season.teamId) {
      int eventMinute = -1;
      if (option.supportsMinute) {
        final pickedMinute = await _showQuickGoalMinutePicker(option, team);
        if (!mounted || pickedMinute == null) {
          return;
        }
        eventMinute = pickedMinute;
      }
      widget.onQuickEvent(
        QuickSoccerEventPayload(
          team: team,
          eventType: option.eventType,
          eventData: option.eventData,
          eventMinute: eventMinute,
          periodOverride: _periodOverride,
          label: option.fullLabel,
        ),
      );
      return;
    }

    final players = await _ensureMyTeamPlayers();
    if (!mounted) return;

    // If roster has no players, save as a team event (prompting for minute if it's a goal).
    if (players.isEmpty) {
      int eventMinute = -1;
      if (option.supportsMinute) {
        final pickedMinute = await _showQuickGoalMinutePicker(option, team);
        if (!mounted || pickedMinute == null) {
          return;
        }
        eventMinute = pickedMinute;
      }
      widget.onQuickEvent(
        QuickSoccerEventPayload(
          team: team,
          eventType: option.eventType,
          eventData: option.eventData,
          eventMinute: eventMinute,
          periodOverride: _periodOverride,
          label: option.fullLabel,
        ),
      );
      return;
    }

    final selection = await _showQuickPlayerPicker(option, players);
    if (!mounted || selection == null || !selection.committed) {
      return;
    }

    widget.onQuickEvent(
      QuickSoccerEventPayload(
        team: team,
        player: selection.player,
        assistPlayer: selection.assistPlayer,
        eventType: option.eventType,
        eventData: option.eventData,
        eventMinute: selection.eventMinute,
        periodOverride: _periodOverride,
        label: option.fullLabel,
      ),
    );
  }

  String _disambiguatedPlayerName(Player player, List<Player> allPlayers) {
    final last = player.lastName.trim();
    final first = player.firstName.trim();
    if (last.isEmpty) return first;
    final duplicateLastName = allPlayers.any(
      (other) =>
          other.id != player.id &&
          other.lastName.trim().toLowerCase() == last.toLowerCase(),
    );
    if (duplicateLastName && first.isNotEmpty) {
      return '${first[0]}. $last';
    }
    return last;
  }

  String? _formattedJerseyNumber(Player player) {
    final raw = player.getDisplayNumber(widget.game);
    final parsed = int.tryParse(raw);
    if (parsed != null && parsed < 0) {
      return null;
    }
    return '#$raw';
  }

  int _parseEventMinute(String raw) {
    final parsed = int.tryParse(raw.trim());
    return (parsed != null && parsed > 0) ? parsed : -1;
  }

  Widget _buildMinuteInputField({
    required ValueChanged<String> onChanged,
    bool autofocus = false,
    ValueChanged<String>? onSubmitted,
  }) {
    return TextField(
      key: const ValueKey('quick_picker_minute_input'),
      autofocus: autofocus,
      keyboardType: TextInputType.number,
      textInputAction:
          onSubmitted != null ? TextInputAction.done : TextInputAction.next,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(3),
      ],
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      decoration: InputDecoration(
        labelText: 'Game Minute (optional)',
        hintText: 'e.g. 23',
        suffixText: "'",
        prefixIcon: const Icon(Icons.timer_outlined, size: 18),
        isDense: true,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 10,
        ),
      ),
    );
  }

  Future<int?> _showQuickGoalMinutePicker(
    SoccerQuickStatOption option,
    Team team,
  ) async {
    String rawMinute = '';
    bool committed = false;
    final periodBadge = _targetPeriodDisplayForModal();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final bottomInset = MediaQuery.of(sheetContext).viewInsets.bottom;

        void saveAndClose() {
          committed = true;
          Navigator.of(sheetContext).pop();
        }

        return Padding(
          padding: EdgeInsets.fromLTRB(16, 10, 16, 16 + bottomInset),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: option.color.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        option.icon,
                        color: option.color,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            option.fullLabel,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            '${team.shortName} • $periodBadge',
                            style: TextStyle(
                              fontSize: 12,
                              color: theme.colorScheme.onSurface
                                  .withValues(alpha: 0.65),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('quick_picker_close'),
                      icon: const Icon(Icons.close),
                      tooltip: 'Cancel',
                      onPressed: () {
                        committed = false;
                        Navigator.of(sheetContext).pop();
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _buildMinuteInputField(
                  onChanged: (value) => rawMinute = value,
                  onSubmitted: (value) {
                    rawMinute = value;
                    saveAndClose();
                  },
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  key: const ValueKey('quick_picker_save_goal'),
                  style: FilledButton.styleFrom(
                    backgroundColor: option.color,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: saveAndClose,
                  icon: Icon(option.icon, size: 18),
                  label: Text(
                    'Save ${option.shortLabel}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (!committed) {
      return null;
    }

    return _parseEventMinute(rawMinute);
  }

  Future<_PlayerSelectionResult?> _showQuickPlayerPicker(
    SoccerQuickStatOption option,
    List<Player> players,
  ) async {
    String rawMinute = '';
    bool choosingAssist = false;
    bool committed = false;
    Player? chosenScorer;
    Player? chosenAssister;

    final periodBadge = _targetPeriodDisplayForModal();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (sheetContext, setModalState) {
            final theme = Theme.of(sheetContext);
            final screenHeight = MediaQuery.of(sheetContext).size.height;
            final bottomInset = MediaQuery.of(sheetContext).viewInsets.bottom;
            final maxHeight =
                (screenHeight - bottomInset).clamp(240.0, screenHeight * 0.78);
            final teammates = choosingAssist && chosenScorer != null
                ? players.where((p) => p.id != chosenScorer!.id).toList()
                : players;

            return Padding(
              padding: EdgeInsets.only(bottom: bottomInset),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxHeight),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 36,
                          height: 4,
                          decoration: BoxDecoration(
                            color: theme.colorScheme.onSurface
                                .withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          if (choosingAssist)
                            IconButton(
                              key: const ValueKey('quick_picker_back'),
                              icon: const Icon(Icons.arrow_back),
                              tooltip: 'Back to scorer',
                              onPressed: () {
                                setModalState(() {
                                  choosingAssist = false;
                                  chosenScorer = null;
                                  committed = false;
                                });
                              },
                            )
                          else
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: option.color.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                option.icon,
                                color: option.color,
                                size: 20,
                              ),
                            ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  choosingAssist
                                      ? 'Assist on ${chosenScorer!.displayName}\'s ${option.shortLabel}?'
                                      : option.fullLabel,
                                  style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.bold,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  choosingAssist
                                      ? 'Tap passer or save unassisted'
                                      : '${_myTeam.shortName} • $periodBadge',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: theme.colorScheme.onSurface
                                        .withValues(alpha: 0.65),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            key: const ValueKey('quick_picker_close'),
                            icon: const Icon(Icons.close),
                            tooltip: choosingAssist
                                ? 'Save without assist'
                                : 'Cancel',
                            onPressed: () {
                              if (!choosingAssist) {
                                committed = false;
                              }
                              Navigator.of(sheetContext).pop();
                            },
                          ),
                        ],
                      ),
                      if (option.supportsMinute) ...[
                        const SizedBox(height: 12),
                        _buildMinuteInputField(
                          onChanged: (value) => rawMinute = value,
                        ),
                      ],
                      const SizedBox(height: 12),
                      if (choosingAssist)
                        FilledButton.tonalIcon(
                          key: const ValueKey('quick_picker_no_assist'),
                          onPressed: () {
                            Navigator.of(sheetContext).pop();
                          },
                          icon:
                              const Icon(Icons.check_circle_outline, size: 18),
                          label: const Text(
                            'No Assist — Save Unassisted',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                        )
                      else if (option.supportsOwnGoal)
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                key: const ValueKey('quick_picker_no_player'),
                                onPressed: () {
                                  committed = true;
                                  chosenScorer = null;
                                  Navigator.of(sheetContext).pop();
                                },
                                icon:
                                    const Icon(Icons.groups_outlined, size: 18),
                                label: Text(
                                  'Team (${_myTeam.shortName})',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w600),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton.icon(
                              key: const ValueKey('quick_picker_own_goal'),
                              onPressed: () {
                                committed = true;
                                chosenScorer = Player(
                                  id: -2,
                                  teamId: _myTeam.id,
                                  seasonId: widget.season.id,
                                  firstName: 'Own',
                                  lastName: 'Goal',
                                  number: -1,
                                );
                                Navigator.of(sheetContext).pop();
                              },
                              icon: const Icon(Icons.swap_horiz, size: 18),
                              label: const Text(
                                'Own Goal',
                                style: TextStyle(fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        )
                      else
                        OutlinedButton.icon(
                          key: const ValueKey('quick_picker_no_player'),
                          onPressed: () {
                            committed = true;
                            chosenScorer = null;
                            Navigator.of(sheetContext).pop();
                          },
                          icon: const Icon(Icons.groups_outlined, size: 18),
                          label: Text(
                            'Team / No Player (${_myTeam.shortName})',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      const SizedBox(height: 12),
                      Flexible(
                        child: GridView.builder(
                          shrinkWrap: true,
                          itemCount: teammates.length,
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 155,
                            mainAxisExtent: 60,
                            crossAxisSpacing: 8,
                            mainAxisSpacing: 8,
                          ),
                          itemBuilder: (context, index) {
                            final player = teammates[index];
                            final jersey = _formattedJerseyNumber(player);
                            final shortName =
                                _disambiguatedPlayerName(player, players);

                            return Material(
                              color: theme.colorScheme.surfaceContainerHighest
                                  .withValues(alpha: 0.55),
                              borderRadius: BorderRadius.circular(12),
                              child: InkWell(
                                key: ValueKey('quick_player_${player.id}'),
                                borderRadius: BorderRadius.circular(12),
                                onTap: () {
                                  if (choosingAssist) {
                                    chosenAssister = player;
                                    Navigator.of(sheetContext).pop();
                                    return;
                                  }

                                  final hasOtherTeammates = players
                                      .any((other) => other.id != player.id);
                                  if (option.promptsAssist &&
                                      hasOtherTeammates) {
                                    setModalState(() {
                                      chosenScorer = player;
                                      committed = true;
                                      choosingAssist = true;
                                    });
                                  } else {
                                    chosenScorer = player;
                                    committed = true;
                                    Navigator.of(sheetContext).pop();
                                  }
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 6),
                                  child: Row(
                                    children: [
                                      ResponsiveAvatar(
                                        imageUrl: player.displayImageForStats,
                                        initials:
                                            '${player.firstName.isNotEmpty ? player.firstName[0] : ''}${player.lastName.isNotEmpty ? player.lastName[0] : ''}',
                                        size: 18,
                                        backgroundColor: _myTeam.color1,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            if (jersey != null)
                                              Text(
                                                jersey,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w800,
                                                  color: option.color,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            Text(
                                              shortName,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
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

    if (!committed) {
      return null;
    }

    return _PlayerSelectionResult(
      committed: true,
      player: chosenScorer,
      assistPlayer: chosenAssister,
      eventMinute: option.supportsMinute ? _parseEventMinute(rawMinute) : -1,
    );
  }

  @override
  Widget build(BuildContext context) {
    // Hide quick-entry bar for imported summary-only games.
    if (widget.game.allGameEvents.any((e) => e.isFromImport)) {
      return const SizedBox.shrink();
    }

    final screenHeight = MediaQuery.of(context).size.height;
    final defaultExpanded = widget.initiallyExpanded ??
        (widget.game.gameStatus.index < 9 && screenHeight >= 520);
    final isExpanded = _isExpanded ?? defaultExpanded;

    final theme = Theme.of(context);
    final activeTeamColor = _activeTeam.color1;

    return Card(
      key: const ValueKey('soccer_quick_event_bar'),
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: activeTeamColor.withValues(alpha: 0.35),
          width: 1.2,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildHeaderRow(theme, isExpanded),
            if (isExpanded) ...[
              const SizedBox(height: 8),
              LayoutBuilder(
                builder: (context, constraints) {
                  final isWide = constraints.maxWidth >= 560;
                  return _buildStatPad(theme, isWide);
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildHeaderRow(ThemeData theme, bool isExpanded) {
    return Row(
      children: [
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest
                  .withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _buildTeamSegment(
                    key: const ValueKey('quick_team_mine'),
                    team: _myTeam,
                    isSelected: !_isOpponentSelected,
                    isOpponent: false,
                    theme: theme,
                    onTap: () {
                      setState(() {
                        _isOpponentSelected = false;
                        _isExpanded = true;
                      });
                    },
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: _buildTeamSegment(
                    key: const ValueKey('quick_team_opponent'),
                    team: _opponentTeam,
                    isSelected: _isOpponentSelected,
                    isOpponent: true,
                    theme: theme,
                    onTap: () {
                      setState(() {
                        _isOpponentSelected = true;
                        _isExpanded = true;
                      });
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        _buildPeriodSelector(theme),
        const SizedBox(width: 2),
        IconButton(
          key: const ValueKey('quick_bar_collapse_toggle'),
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
          tooltip: isExpanded ? 'Collapse quick stats' : 'Expand quick stats',
          icon: Icon(
            isExpanded ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
            size: 22,
          ),
          onPressed: () {
            setState(() {
              _isExpanded = !isExpanded;
            });
          },
        ),
      ],
    );
  }

  Widget _buildTeamSegment({
    required Key key,
    required Team team,
    required bool isSelected,
    required bool isOpponent,
    required ThemeData theme,
    required VoidCallback onTap,
  }) {
    final bgColor = isSelected ? theme.colorScheme.surface : Colors.transparent;
    final borderColor = isSelected
        ? team.color1.withValues(alpha: 0.55)
        : Colors.transparent;

    return Material(
      color: bgColor,
      borderRadius: BorderRadius.circular(8),
      elevation: isSelected ? 1 : 0,
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: borderColor, width: 1),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: team.color1,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  team.shortName,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                    color: isSelected
                        ? theme.colorScheme.onSurface
                        : theme.colorScheme.onSurface.withValues(alpha: 0.7),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (isOpponent) ...[
                const SizedBox(width: 4),
                Icon(
                  Icons.bolt_rounded,
                  size: 14,
                  color: isSelected
                      ? Colors.amber.shade700
                      : theme.colorScheme.onSurface.withValues(alpha: 0.45),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPeriodSelector(ThemeData theme) {
    final activePeriod = _effectivePeriodIndex();
    final isOverridden = _periodOverride != null;

    return PopupMenuButton<int>(
      key: const ValueKey('quick_period_selector'),
      tooltip: 'Select Half / Period',
      onSelected: (value) {
        if (value == -1) {
          setState(() {
            _periodOverride = null;
          });
        } else if (value == -2) {
          setState(() {
            _periodOverride = null;
          });
          widget.onAdvancePeriod?.call();
        } else {
          setState(() {
            _periodOverride = value;
          });
        }
      },
      itemBuilder: (context) => [
        if (widget.game.gameStatus.index < 9)
          CheckedPopupMenuItem<int>(
            value: -1,
            checked: !isOverridden,
            child: Text('Auto (${widget.game.gameStatus.display})'),
          ),
        CheckedPopupMenuItem<int>(
          value: 1,
          checked: isOverridden && activePeriod == 1,
          child: const Text('1st Half'),
        ),
        CheckedPopupMenuItem<int>(
          value: 3,
          checked: isOverridden && activePeriod == 3,
          child: const Text('2nd Half'),
        ),
        CheckedPopupMenuItem<int>(
          value: 5,
          checked: isOverridden && activePeriod == 5,
          child: const Text('1st OT'),
        ),
        CheckedPopupMenuItem<int>(
          value: 7,
          checked: isOverridden && activePeriod == 7,
          child: const Text('2nd OT'),
        ),
        CheckedPopupMenuItem<int>(
          value: 8,
          checked: isOverridden && activePeriod == 8,
          child: const Text('Shootout'),
        ),
        if (widget.onAdvancePeriod != null &&
            widget.game.gameStatus.index > 0 &&
            widget.game.gameStatus.index < 8) ...[
          const PopupMenuDivider(),
          const PopupMenuItem<int>(
            value: -2,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.skip_next, size: 18),
                SizedBox(width: 8),
                Flexible(child: Text('Advance Period')),
              ],
            ),
          ),
        ],
      ],
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: isOverridden
              ? theme.colorScheme.primaryContainer
              : theme.colorScheme.surfaceContainerHighest
                  .withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _periodPillLabel(),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: isOverridden
                    ? theme.colorScheme.onPrimaryContainer
                    : theme.colorScheme.onSurface,
              ),
            ),
            const SizedBox(width: 2),
            Icon(
              Icons.arrow_drop_down,
              size: 16,
              color: isOverridden
                  ? theme.colorScheme.onPrimaryContainer
                  : theme.colorScheme.onSurface.withValues(alpha: 0.7),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatPad(ThemeData theme, bool isWide) {
    final shots = SoccerQuickEventBar.shotOptions;
    final others = SoccerQuickEventBar.otherOptions;

    if (isWide) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildButtonRow(shots, theme, useWideLabels: true),
          const SizedBox(height: 6),
          _buildButtonRow(others, theme, useWideLabels: true),
        ],
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildButtonRow(shots, theme, useWideLabels: false),
        const SizedBox(height: 6),
        _buildButtonRow(others.sublist(0, 4), theme, useWideLabels: false),
        const SizedBox(height: 6),
        _buildButtonRow(others.sublist(4), theme, useWideLabels: false),
      ],
    );
  }

  Widget _buildButtonRow(
    List<SoccerQuickStatOption> options,
    ThemeData theme, {
    required bool useWideLabels,
  }) {
    final children = <Widget>[];
    for (int i = 0; i < options.length; i++) {
      if (i > 0) {
        // Slightly wider visual divider between scoring shots (0..1) and non-goal shots (2..5)
        final isGoalToNonGoalBoundary =
            options == SoccerQuickEventBar.shotOptions && i == 2;
        children.add(SizedBox(width: isGoalToNonGoalBoundary ? 8 : 5));
      }
      children.add(
        Expanded(
          child: _buildStatButton(
            options[i],
            theme,
            useWideLabels: useWideLabels,
          ),
        ),
      );
    }
    return Row(children: children);
  }

  Widget _buildStatButton(
    SoccerQuickStatOption option,
    ThemeData theme, {
    required bool useWideLabels,
  }) {
    final isDark = theme.brightness == Brightness.dark;
    final bgColor = option.isFilled
        ? option.color.withValues(alpha: isDark ? 0.85 : 0.92)
        : option.color.withValues(alpha: isDark ? 0.22 : 0.11);
    final fgColor = option.isFilled
        ? Colors.white
        : (isDark
            ? Color.lerp(option.color, Colors.white, 0.45)!
            : option.color);
    final borderColor = option.isFilled
        ? option.color
        : option.color.withValues(alpha: isDark ? 0.55 : 0.35);

    return Material(
      color: bgColor,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        key: ValueKey('quick_stat_${option.id}'),
        borderRadius: BorderRadius.circular(8),
        onTap: () => _onStatButtonTapped(option),
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: borderColor, width: 1),
          ),
          alignment: Alignment.center,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              useWideLabels ? option.wideLabel : option.shortLabel,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: fgColor,
              ),
              maxLines: 1,
            ),
          ),
        ),
      ),
    );
  }
}
