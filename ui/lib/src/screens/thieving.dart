import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart' hide Action;
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/compact_food_selector.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/game_mode_widgets.dart';
import 'package:ui/src/widgets/game_scaffold.dart';
import 'package:ui/src/widgets/hp_bar.dart';
import 'package:ui/src/widgets/mastery_pool.dart';
import 'package:ui/src/widgets/skill_fab.dart';
import 'package:ui/src/widgets/skill_image.dart';
import 'package:ui/src/widgets/skill_overflow_menu.dart';
import 'package:ui/src/widgets/skill_progress.dart';
import 'package:ui/src/widgets/style.dart';
import 'package:ui/src/widgets/thieving_drops_dialog.dart';
import 'package:ui/src/widgets/tweened_progress_indicator.dart';
import 'package:ui/src/widgets/xp_badges_row.dart';

class ThievingPage extends StatefulWidget {
  const ThievingPage({super.key});

  @override
  State<ThievingPage> createState() => _ThievingPageState();
}

class _ThievingPageState extends State<ThievingPage> {
  final Set<String> _collapsedAreas = {};

  @override
  Widget build(BuildContext context) {
    const skill = Skill.thieving;
    final state = context.state;
    final skillState = state.skillState(skill);
    final playerHp = state.playerHp;
    final maxPlayerHp = state.maxPlayerHp;
    final registries = state.registries;

    // Get all thieving actions from the registry
    final thievingActions = registries.thieving.actions;

    // Try to restore the last selected action from persisted state,
    // falling back to the currently active action if none saved.
    final savedActionId =
        state.selectedSkillAction(skill) ?? state.currentActionId?.localId;
    ThievingAction? savedAction;
    if (savedActionId != null) {
      savedAction = thievingActions.cast<ThievingAction?>().firstWhere(
        (a) => a?.id.localId == savedActionId,
        orElse: () => null,
      );
    }

    // Use saved action if available, otherwise default to first action
    final selectedAction = savedAction ?? thievingActions.first;

    // Group actions by area (each action already stores its area reference)
    final actionsByArea = <ThievingArea, List<ThievingAction>>{};
    for (final action in thievingActions) {
      actionsByArea.putIfAbsent(action.area, () => []).add(action);
    }

    return GameScaffold(
      title: const Text('Thieving'),
      actions: const [SkillOverflowMenu(skill: skill)],
      floatingActionButton: const SkillFab(skill: skill),
      body: Column(
        children: [
          PermadeathBanner(mode: state.gameMode),
          SkillProgress(skillState: skillState),
          const MasteryPoolProgress(skill: skill),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(
              children: [
                PlayerHpDisplay(
                  currentHp: playerHp,
                  maxHp: maxPlayerHp,
                  showAutoEat: state.hasAutoEat,
                  autoEatThresholdPercent: state
                      .createCombatModifierProvider(
                        conditionContext: ConditionContext.empty,
                      )
                      .autoEatThreshold,
                ),
                const SizedBox(height: 8),
                CompactFoodSelector(
                  equipment: state.equipment,
                  canEat:
                      state.equipment.selectedFood != null &&
                      playerHp < maxPlayerHp,
                ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  _SelectedActionDisplay(
                    action: selectedAction,
                    onStart: () {
                      context.dispatch(
                        ToggleActionAction(action: selectedAction),
                      );
                    },
                  ),
                  const SizedBox(height: 24),
                  _ActionList(
                    actionsByArea: actionsByArea,
                    selectedAction: selectedAction,
                    collapsedAreas: _collapsedAreas,
                    onSelect: (action) {
                      context.dispatch(
                        SetSelectedSkillAction(
                          skill: skill,
                          actionId: action.id.localId,
                        ),
                      );
                    },
                    onToggleArea: (areaName) {
                      setState(() {
                        if (_collapsedAreas.contains(areaName)) {
                          _collapsedAreas.remove(areaName);
                        } else {
                          _collapsedAreas.add(areaName);
                        }
                      });
                    },
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SelectedActionDisplay extends StatelessWidget {
  const _SelectedActionDisplay({required this.action, required this.onStart});

  final ThievingAction action;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final actionState = state.actionState(action.id);
    final isActive = state.isActionActive(action);
    final canStart = state.canStartAction(action);
    final isStunned = state.isStunned;
    final canToggle = (canStart || isActive) && !isStunned;

    // Calculate stealth and success chance
    final thievingLevel = state.skillState(Skill.thieving).skillLevel;
    final masteryLevel = actionState.masteryLevel;
    final stealth = calculateStealth(thievingLevel, masteryLevel);
    final successChance = ((100 + stealth) / (100 + action.perception)).clamp(
      0.0,
      1.0,
    );

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isActive
            ? Style.activeColorLight
            : isStunned
            ? Style.errorColorLight
            : Style.containerBackgroundLight,
        border: Border.all(
          color: isActive
              ? Style.activeColor
              : isStunned
              ? Style.errorColor
              : Style.iconColorDefault,
          width: isActive ? 2 : 1,
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isStunned) ...[
            Text(
              'Stunned',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Style.stunnedTextColor,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
          ],
          // Header: NPC Image + Pickpocket + NPC Name
          if (action.media != null) ...[
            Center(
              child: CachedImage(
                assetPath: action.media,
                size: Style.featuredImageSize,
              ),
            ),
            const SizedBox(height: 8),
          ],
          const Text(
            'Pickpocket',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: Style.textColorSecondary),
          ),
          Text(
            action.name,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),

          // Mastery progress
          MasteryProgressCell(masteryXp: actionState.masteryXp),
          const SizedBox(height: 12),

          XpBadgesRow(action: action),
          const SizedBox(height: 16),

          // Stats
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              Column(
                children: [
                  const Text(
                    'Success',
                    style: TextStyle(
                      fontSize: 12,
                      color: Style.textColorSecondary,
                    ),
                  ),
                  Text(
                    percentToString(successChance),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              Column(
                children: [
                  const Text(
                    'Max Gold',
                    style: TextStyle(
                      fontSize: 12,
                      color: Style.textColorSecondary,
                    ),
                  ),
                  Text(
                    '${action.maxGold}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              Column(
                children: [
                  const Text(
                    'Stealth',
                    style: TextStyle(
                      fontSize: 12,
                      color: Style.textColorSecondary,
                    ),
                  ),
                  Text(
                    '$stealth',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Progress bar
          _ThievingProgressBar(action: action),
          const SizedBox(height: 16),

          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => ThievingDropsDialog(action: action),
                  ),
                  child: const Text('Drops'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton(
                  onPressed: canToggle ? onStart : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isActive ? Style.activeColor : null,
                  ),
                  child: Text(isActive ? 'Stop' : 'Pickpocket'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ThievingProgressBar extends StatelessWidget {
  const _ThievingProgressBar({required this.action});

  final ThievingAction action;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final isActive = state.isActionActive(action);
    final isStunned = state.isStunned;

    // Calculate progress and styling
    ProgressAt progress;
    bool animate;
    Color barColor;
    String label;

    if (isStunned) {
      // Show stun countdown progress
      final stunTicksRemaining = state.stunned.ticksRemaining;
      progress = ProgressAt(
        lastUpdateTime: state.updatedAt,
        progressTicks: stunnedDurationTicks - stunTicksRemaining,
        totalTicks: stunnedDurationTicks,
      );
      animate = true;
      barColor = Style.progressForegroundColorError;
      label = 'Stunned';
    } else if (isActive) {
      // Show action progress
      final progressTicks = state.activeProgress(action);
      final totalTicks = ticksFromDuration(thievingDuration);
      progress = ProgressAt(
        lastUpdateTime: state.updatedAt,
        progressTicks: progressTicks,
        totalTicks: totalTicks,
      );
      animate = true;
      barColor = Style.progressForegroundColorWarning;
      label = 'Pickpocketing...';
    } else {
      // Idle state
      progress = ProgressAt.zero(state.updatedAt);
      animate = false;
      barColor = Style.iconColorDefault;
      label = 'Idle';
    }

    return Column(
      children: [
        SizedBox(
          height: 24,
          child: Stack(
            children: [
              TweenedProgressIndicator(
                progress: progress,
                animate: animate,
                height: 24,
                backgroundColor: Style.progressBackgroundColor,
                color: barColor,
              ),
              Center(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: progress.progress > 0.5
                        ? Style.textColorPrimary
                        : Style.progressTextDark,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ActionList extends StatelessWidget {
  const _ActionList({
    required this.actionsByArea,
    required this.selectedAction,
    required this.collapsedAreas,
    required this.onSelect,
    required this.onToggleArea,
  });

  final Map<ThievingArea, List<ThievingAction>> actionsByArea;
  final ThievingAction selectedAction;
  final Set<String> collapsedAreas;
  final void Function(ThievingAction) onSelect;
  final void Function(String) onToggleArea;

  @override
  Widget build(BuildContext context) {
    final skillState = context.state.skillState(Skill.thieving);
    final skillLevel = skillState.skillLevel;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'NPCs',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        ...actionsByArea.entries.map((entry) {
          final area = entry.key;
          final actions = entry.value;
          final isCollapsed = collapsedAreas.contains(area.name);

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Area header with collapse toggle
              InkWell(
                onTap: () => onToggleArea(area.name),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Style.categoryHeaderColor,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        isCollapsed ? Icons.arrow_right : Icons.arrow_drop_down,
                        size: 24,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        area.name,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              // Actions list (if not collapsed)
              if (!isCollapsed)
                ...actions.map((action) {
                  final isSelected = action.name == selectedAction.name;
                  final isUnlocked = skillLevel >= action.unlockLevel;

                  if (!isUnlocked) {
                    return Card(
                      margin: const EdgeInsets.only(
                        left: 16,
                        top: 4,
                        bottom: 4,
                      ),
                      color: Style.cellBackgroundColorLocked,
                      child: ListTile(
                        leading: const Icon(
                          Icons.lock,
                          color: Style.textColorSecondary,
                        ),
                        title: Row(
                          children: [
                            const Text(
                              'Unlocked at ',
                              style: TextStyle(color: Style.textColorSecondary),
                            ),
                            const SkillImage(skill: Skill.thieving, size: 14),
                            Text(
                              ' Level ${action.unlockLevel}',
                              style: const TextStyle(
                                color: Style.textColorSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  // Calculate success chance for this action
                  final state = context.state;
                  final actionState = state.actionState(action.id);
                  final thievingLevel = state
                      .skillState(Skill.thieving)
                      .skillLevel;
                  final masteryLevel = actionState.masteryLevel;
                  final stealth = calculateStealth(thievingLevel, masteryLevel);
                  final successChance = thievingSuccessChance(
                    stealth,
                    action.perception,
                  );

                  return Card(
                    margin: const EdgeInsets.only(left: 16, top: 4, bottom: 4),
                    color: isSelected ? Style.selectedColorLight : null,
                    child: ListTile(
                      leading: action.media != null
                          ? CachedImage(assetPath: action.media)
                          : null,
                      title: Text(action.name),
                      subtitle: Text(
                        'Perception ${action.perception} • '
                        '${percentToString(successChance)} Success • '
                        'Max Hit ${action.maxHit}',
                      ),
                      trailing: isSelected
                          ? const Icon(
                              Icons.check_circle,
                              color: Style.selectedColor,
                            )
                          : null,
                      onTap: () => onSelect(action),
                    ),
                  );
                }),
              const SizedBox(height: 8),
            ],
          );
        }),
      ],
    );
  }
}
