import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/services/ui_preferences.dart';
import 'package:ui/src/widgets/action_image.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/mastery_pool.dart';
import 'package:ui/src/widgets/style.dart';

/// A dialog that lets the player spend mastery pool XP to level up action
/// mastery levels.
class SpendMasteryDialog extends StatefulWidget {
  const SpendMasteryDialog({
    required this.skill,
    this.realm = Realm.melvor,
    super.key,
  });

  final Skill skill;

  /// The realm whose pool is spent, on that realm's actions.
  final Realm realm;

  @override
  State<SpendMasteryDialog> createState() => _SpendMasteryDialogState();
}

class _SpendMasteryDialogState extends State<SpendMasteryDialog> {
  /// Where the chosen level increment is remembered, for every skill.
  static const incrementKey = 'spendMasteryIncrement';

  /// Where the "claim tokens when spending" choice is remembered.
  static const claimTokensKey = 'spendMasteryClaimTokens';

  int _selectedIncrement = uiPreferences.getInt(incrementKey) ?? 1;
  bool _claimTokens = uiPreferences.getBool(claimTokensKey) ?? false;

  @override
  Widget build(BuildContext context) {
    return StoreConnector<GlobalState, GlobalState>(
      converter: (store) => store.state,
      builder: (context, state) {
        final unmastered = state.registries
            .masteryActionsForSkill(widget.skill, realm: widget.realm)
            .where((a) => state.actionState(a.id).masteryLevel < 99);
        // In the order of the skill's own screen. Mining's doesn't set
        // essence apart from ore.
        final actions = widget.skill == Skill.mining
            ? unmastered.inUnlockOrder()
            : unmastered.byCategoryInUnlockOrder();
        final maxPoolXp = state.masteryPoolCap(
          widget.skill,
          realm: widget.realm,
        );
        // Mastery tokens fill the Melvor pool only.
        final heldTokens = widget.realm == Realm.melvor
            ? state.heldMasteryTokenCount(widget.skill)
            : 0;
        final claimableTokens = state.claimableMasteryTokenCount(widget.skill);
        final useTokens = _claimTokens && heldTokens > 0;
        // With tokens spent too, show the pool as if they were claimed.
        final shown = useTokens
            ? state.claimAllMasteryTokens(widget.skill)
            : state;
        final shownSkill = shown.skillState(widget.skill);

        return AlertDialog(
          title: const Text('Spend Mastery XP'),
          content: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Pool progress bar
                MasteryPoolBar(
                  currentXp: shownSkill.masteryPoolXpIn(widget.realm),
                  maxXp: maxPoolXp,
                ),
                const SizedBox(height: 12),
                OverflowBar(
                  spacing: 8,
                  overflowSpacing: 8,
                  overflowAlignment: OverflowBarAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (heldTokens > 0)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ElevatedButton(
                              onPressed: claimableTokens > 0
                                  ? () => context.dispatch(
                                      ClaimAllMasteryTokensAction(
                                        skill: widget.skill,
                                      ),
                                    )
                                  : null,
                              child: Text('Claim Tokens ($heldTokens)'),
                            ),
                          ),
                        _SpreadButton(
                          skill: widget.skill,
                          realm: widget.realm,
                          state: state,
                          claimTokens: useTokens,
                          canSpread: shown.canSpreadMasteryPoolXp(
                            widget.skill,
                            realm: widget.realm,
                          ),
                        ),
                      ],
                    ),
                    _IncrementSelector(
                      selected: _selectedIncrement,
                      onChanged: (value) {
                        setState(() {
                          _selectedIncrement = value;
                        });
                        uiPreferences.setInt(incrementKey, value);
                      },
                    ),
                  ],
                ),
                if (heldTokens > 0)
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Claim tokens when spending'),
                    value: _claimTokens,
                    onChanged: (value) {
                      setState(() => _claimTokens = value);
                      uiPreferences.setBool(claimTokensKey, value: value);
                    },
                  ),
                const SizedBox(height: 8),
                Flexible(
                  // Built lazily: this redraws on every tick, and a skill can
                  // have well over a hundred actions.
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: actions.length,
                    itemBuilder: (context, index) => _ActionMasteryRow(
                      skill: widget.skill,
                      action: actions[index],
                      state: shown,
                      increment: _selectedIncrement,
                      claimTokens: useTokens,
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }
}

/// Selector for choosing level increment (+1, +5, +10).
class _IncrementSelector extends StatelessWidget {
  const _IncrementSelector({required this.selected, required this.onChanged});

  final int selected;
  final void Function(int) onChanged;

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<int>(
      segments: const [
        ButtonSegment<int>(value: 1, label: Text('+1')),
        ButtonSegment<int>(value: 5, label: Text('+5')),
        ButtonSegment<int>(value: 10, label: Text('+10')),
      ],
      selected: {selected},
      onSelectionChanged: (selection) {
        if (selection.isNotEmpty) {
          onChanged(selection.first);
        }
      },
    );
  }
}

class _ActionMasteryRow extends StatelessWidget {
  const _ActionMasteryRow({
    required this.skill,
    required this.action,
    required this.state,
    required this.increment,
    required this.claimTokens,
  });

  final Skill skill;
  final Masterable action;

  /// The state to price levels against: with [claimTokens], the one with
  /// the tokens already claimed.
  final GlobalState state;
  final int increment;
  final bool claimTokens;

  @override
  Widget build(BuildContext context) {
    final actionState = state.actionState(action.id);
    final masteryXp = actionState.masteryXp;
    final progress = masteryProgressForXp(masteryXp);
    final currentLevel = actionState.masteryLevel;

    // Calculate actual levels we can add (might be less than increment if near
    // max level 99)
    const maxMasteryLevel = 99;
    final levelsUntilMax = (maxMasteryLevel - currentLevel).clamp(
      0,
      maxMasteryLevel,
    );
    final isMaxLevel = currentLevel >= maxMasteryLevel;
    // The button buys as many of the increment's levels as the pool covers,
    // so a +5 the pool can't fully pay for still buys what it can.
    final affordable = state.affordableMasteryLevels(
      skill,
      action.id,
      increment,
    );
    final canAfford = affordable > 0;
    final actualLevels = canAfford
        ? affordable
        : increment.clamp(0, levelsUntilMax);

    // Calculate total cost for all levels
    final totalCost = isMaxLevel
        ? null
        : state.masteryLevelUpCostForLevels(action.id, actualLevels);
    final realm = action.placement.realm;
    final crossedCheckpoint = totalCost != null
        ? state.masteryPoolCheckpointCrossed(skill, totalCost, realm: realm)
        : null;

    // Green if affordable without crossing checkpoint, yellow if crossing,
    // red if insufficient.
    final Color buttonColor;
    if (isMaxLevel || actualLevels == 0) {
      buttonColor = Style.textColorSecondary;
    } else if (!canAfford) {
      buttonColor = Style.errorColor;
    } else if (crossedCheckpoint != null) {
      buttonColor = Style.warningColor;
    } else {
      buttonColor = Style.successColor;
    }

    // Calculate XP needed to next level
    final xpToNextLevel = progress.nextLevelXp != null
        ? progress.nextLevelXp! - masteryXp
        : 0;
    // Mastery XP is fractional; show the cost rounded up.
    final costShown = (totalCost ?? xpToNextLevel).ceil();

    final globalPctIncrease = masteryXpGlobalPercentIncrease(
      state,
      skill,
      actualLevels,
      realm: realm,
    ).toStringAsFixed(1);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(child: ActionImage(action: action)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    action.name,
                    style: const TextStyle(fontWeight: FontWeight.w500),
                  ),
                  const SizedBox(height: 4),
                  // Progress bar showing progress to next level only
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: isMaxLevel ? 1.0 : progress.progress,
                      backgroundColor: Style.progressBackgroundColor,
                    ),
                  ),
                  const SizedBox(height: 4),
                  // The cost goes under the level when they don't fit on one
                  // line. The button says how many levels it buys.
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      spacing: 8,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const CachedImage(
                              assetPath: 'assets/media/main/mastery_header.png',
                              size: 14,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Level $currentLevel',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                        Text(
                          isMaxLevel
                              ? 'MAX'
                              : '${preciseNumberString(costShown)} XP'
                                    ' (+$globalPctIncrease%)',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: Style.textColorSecondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (isMaxLevel || actualLevels == 0)
              const SizedBox(width: 80) // Placeholder for alignment
            else
              Center(
                child: _SpendButton(
                  skill: skill,
                  action: action,
                  levels: actualLevels,
                  buttonColor: buttonColor,
                  canAfford: canAfford,
                  crossedCheckpoint: crossedCheckpoint,
                  claimTokens: claimTokens,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SpendButton extends StatelessWidget {
  const _SpendButton({
    required this.skill,
    required this.action,
    required this.levels,
    required this.buttonColor,
    required this.canAfford,
    required this.crossedCheckpoint,
    required this.claimTokens,
  });

  final Skill skill;
  final Masterable action;
  final int levels;
  final Color buttonColor;
  final bool canAfford;
  final int? crossedCheckpoint;
  final bool claimTokens;

  SpendMasteryPoolAction get _action => SpendMasteryPoolAction(
    skill: skill,
    actionId: action.id,
    levels: levels,
    claimTokens: claimTokens,
  );

  void _spend(BuildContext context) {
    if (crossedCheckpoint != null) {
      showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Warning'),
          content: Text(
            'This will drop your mastery pool below the '
            '$crossedCheckpoint% checkpoint. Continue?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Spend'),
            ),
          ],
        ),
      ).then((confirmed) {
        if ((confirmed ?? false) && context.mounted) {
          context.dispatch(_action);
        }
      });
    } else {
      context.dispatch(_action);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ElevatedButton(
      onPressed: canAfford ? () => _spend(context) : null,
      style: ElevatedButton.styleFrom(
        backgroundColor: canAfford ? buttonColor : Style.textColorSecondary,
        foregroundColor: Colors.white,
        padding: EdgeInsets.zero,
        minimumSize: const Size(40, 40),
        fixedSize: const Size(40, 40),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      child: Text('+$levels'),
    );
  }
}

class _SpreadButton extends StatelessWidget {
  const _SpreadButton({
    required this.skill,
    required this.realm,
    required this.state,
    required this.claimTokens,
    required this.canSpread,
  });
  final Skill skill;
  final Realm realm;
  final GlobalState state;

  /// Whether to spend held mastery tokens too.
  final bool claimTokens;

  /// Whether spending everything would add any levels.
  final bool canSpread;

  SpreadMasteryResult? _preview({required int floorPercent}) => claimTokens
      ? state.spreadMasteryPoolXpClaimingTokens(
          skill,
          floorPercent: floorPercent,
          realm: realm,
        )
      : state.spreadMasteryPoolXp(
          skill,
          floorPercent: floorPercent,
          realm: realm,
        );

  @override
  Widget build(BuildContext context) {
    return ElevatedButton(
      onPressed: canSpread ? () => _showSpreadOptions(context) : null,
      child: const Text('Distribute'),
    );
  }

  void _showSpreadOptions(BuildContext context) {
    // Build preview for each checkpoint floor (from data) + "spend all".
    final bonuses = state.registries.masteryPoolBonuses.forSkill(skill.id);
    final checkpoints = [
      if (bonuses != null)
        for (final b in bonuses.bonuses.reversed)
          if (b.realm == realm) b.percent,
      0,
    ];
    final options = <({int floor, SpreadMasteryResult preview})>[];
    for (final floor in checkpoints) {
      final preview = _preview(floorPercent: floor);
      if (preview != null) {
        options.add((floor: floor, preview: preview));
      }
    }
    if (options.isEmpty) return;

    showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Distribute Mastery'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Spend pool XP on the lowest-level actions first. '
              'Raising total mastery increases XP gained on '
              'every action.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            for (final option in options)
              ListTile(
                title: Text(
                  option.floor > 0 ? 'Spend to ${option.floor}%' : 'Spend all',
                ),
                subtitle: () {
                  final pct = masteryXpGlobalPercentIncrease(
                    state,
                    skill,
                    option.preview.levelsAdded,
                    realm: realm,
                  ).toStringAsFixed(1);
                  return Text(
                    '+${option.preview.levelsAdded}'
                    ' levels (+$pct%)',
                  );
                }(),
                onTap: () => Navigator.of(ctx).pop(option.floor),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
        ],
      ),
    ).then((floor) {
      if (floor != null && context.mounted) {
        context.dispatch(
          SpreadMasteryPoolAction(
            skill: skill,
            floorPercent: floor,
            realm: realm,
            claimTokens: claimTokens,
          ),
        );
      }
    });
  }
}

/// A button that opens the spend mastery pool dialog for a skill.
class SpendMasteryButton extends StatelessWidget {
  const SpendMasteryButton({required this.skill, super.key});

  final Skill skill;

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: () => showDialog<void>(
        context: context,
        builder: (context) => SpendMasteryDialog(skill: skill),
      ),
      icon: const CachedImage(
        assetPath: 'assets/media/main/mastery_pool.png',
        size: 20,
      ),
      label: const Text('Spend Mastery'),
    );
  }
}
