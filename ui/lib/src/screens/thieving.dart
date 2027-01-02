import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart' hide Action;
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/widgets/action_grid.dart' show levelRequirementText;
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/compact_food_selector.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/game_mode_widgets.dart';
import 'package:ui/src/widgets/game_scaffold.dart';
import 'package:ui/src/widgets/gameplay_settings.dart';
import 'package:ui/src/widgets/hp_bar.dart';
import 'package:ui/src/widgets/mastery_pool.dart';
import 'package:ui/src/widgets/realm_selector.dart';
import 'package:ui/src/widgets/remembered_view.dart';
import 'package:ui/src/widgets/selected_action.dart';
import 'package:ui/src/widgets/skill_fab.dart';
import 'package:ui/src/widgets/skill_image.dart';
import 'package:ui/src/widgets/skill_overflow_menu.dart';
import 'package:ui/src/widgets/skill_progress.dart';
import 'package:ui/src/widgets/style.dart';
import 'package:ui/src/widgets/thieving_drops_dialog.dart';
import 'package:ui/src/widgets/tweened_progress_indicator.dart';
import 'package:ui/src/widgets/wide_layout.dart';
import 'package:ui/src/widgets/xp_badges_row.dart';

class ThievingPage extends StatefulWidget {
  const ThievingPage({super.key});

  @override
  State<ThievingPage> createState() => _ThievingPageState();
}

class _ThievingPageState extends State<ThievingPage> {
  final _collapsed = CollapsedSections(preferenceKey: 'thievingCollapsed');
  final _scrollController = RememberedScrollController(
    preferenceKey: 'thievingScroll',
  );
  Realm? _realm;

  @override
  void dispose() {
    _scrollController.dispose();
    _collapsed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const skill = Skill.thieving;
    final state = context.state;
    final skillState = state.skillState(skill);
    final playerHp = state.playerHp;
    final maxPlayerHp = state.maxPlayerHp;
    final realm = _realm ??= initialRealm(state, skill);

    // The selected realm's NPCs, in their areas' order.
    final thievingActions = [
      for (final action in state.registries.thieving.actions)
        if (action.placement.realm == realm) action,
    ];
    final selectedAction = resolveSelectedAction(
      state,
      skill,
      thievingActions,
    )!;

    // Group actions by area (each action already stores its area reference)
    final actionsByArea = <ThievingArea, List<ThievingAction>>{};
    for (final action in thievingActions) {
      actionsByArea.putIfAbsent(action.area, () => []).add(action);
    }

    return GameScaffold(
      title: const Text('Thieving'),
      actions: const [
        GameplaySettingsButton(
          settings: [GameplaySetting.continueThievingOnStun],
        ),
        SkillOverflowMenu(skill: skill),
      ],
      floatingActionButton: const SkillFab(skill: skill),
      body: Column(
        children: [
          PermadeathBanner(mode: state.gameMode),
          RealmSelector(
            skill: skill,
            realms: state.realmsForSkill(skill),
            selected: realm,
            onChanged: (realm) => setState(() => _realm = realm),
          ),
          SkillProgress(skillState: skillState, realm: realm, skill: skill),
          MasteryPoolProgress(skill: skill, realm: realm),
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
                CompactFoodSelector(equipment: state.equipment),
              ],
            ),
          ),
          Expanded(
            child: DetailAndList(
              controller: _scrollController,
              detail: _SelectedActionDisplay(
                action: selectedAction,
                onStart: () {
                  context.dispatch(ToggleActionAction(action: selectedAction));
                },
              ),
              list: _ActionList(
                actionsByArea: actionsByArea,
                selectedAction: selectedAction,
                collapsed: _collapsed,
                onSelect: (action) {
                  context.dispatch(
                    SetSelectedSkillAction(
                      skill: skill,
                      actionId: action.id.localId,
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

void _showDrops(BuildContext context, ThievingAction action) =>
    showDialog<void>(
      context: context,
      builder: (_) => ThievingDropsDialog(action: action),
    );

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
    final damageTypeNotice = state.unmetDamageType(action);

    // Calculate stealth and success chance
    final stealth = state.thievingStealth(action);
    final successChance = thievingSuccessChance(stealth, action.perception);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isActive
            ? Style.activeColorLight
            : Style.containerBackgroundLight,
        border: Border.all(
          color: isActive ? Style.activeColor : Style.iconColorDefault,
          width: isActive ? 2 : 1,
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
          Tooltip(
            message: _successExplanation(stealth, action.perception),
            triggerMode: TooltipTriggerMode.tap,
            showDuration: const Duration(seconds: 10),
            constraints: const BoxConstraints(maxWidth: 320),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _Stat(label: 'Your stealth', value: '$stealth'),
                _Stat(label: 'Their perception', value: '${action.perception}'),
                _Stat(
                  label: 'Success',
                  explained: true,
                  value: progressPercentString(successChance),
                ),
                for (final drop in action.currencyDrops)
                  _Stat(
                    label: 'Max ${drop.currency.abbreviation}',
                    value: '${drop.amount}',
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          if (damageTypeNotice != null) ...[
            Text(
              damageTypeNotice,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Style.errorColor),
            ),
            const SizedBox(height: 8),
          ],

          // Progress bar
          _ThievingProgressBar(action: action),
          const SizedBox(height: 16),

          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _showDrops(context, action),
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

/// How the player's [stealth] and an NPC's [perception] make the success
/// chance (see [thievingSuccessChance]).
String _successExplanation(int stealth, int perception) {
  if (stealth >= perception) {
    return 'Your stealth matches or beats their perception, so you never fail.';
  }
  final chance = progressPercentString(
    thievingSuccessChance(stealth, perception),
  );
  return 'Success: (100 + $stealth) ÷ (100 + $perception) = $chance. '
      'At $perception stealth you never fail. '
      'Thieving levels, mastery and some gear raise stealth.';
}

class _Stat extends StatelessWidget {
  const _Stat({
    required this.label,
    required this.value,
    this.explained = false,
  });

  final String label;
  final String value;

  /// Whether to show an info icon, as a hint that a tooltip explains this.
  final bool explained;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              color: Style.textColorSecondary,
            ),
          ),
          if (explained) ...[
            const SizedBox(width: 2),
            const Icon(
              Icons.info_outline,
              size: 12,
              color: Style.textColorSecondary,
            ),
          ],
        ],
      ),
      Text(value, style: const TextStyle(fontWeight: FontWeight.bold)),
    ],
  );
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
    required this.collapsed,
    required this.onSelect,
  });

  final Map<ThievingArea, List<ThievingAction>> actionsByArea;
  final ThievingAction selectedAction;
  final CollapsedSections collapsed;
  final void Function(ThievingAction) onSelect;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: collapsed,
    builder: (context, _) => _buildList(context),
  );

  Widget _buildList(BuildContext context) {
    final state = context.state;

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
          final areaId = area.id.toJson();
          final isCollapsed = collapsed.isCollapsed(areaId);

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Area header with collapse toggle
              InkWell(
                onTap: () => collapsed.toggle(areaId),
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
                TileColumns(
                  children: actions.map((action) {
                    final isSelected = action.name == selectedAction.name;
                    final isUnlocked = state.meetsLevelRequirements(action);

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
                                style: TextStyle(
                                  color: Style.textColorSecondary,
                                ),
                              ),
                              const SkillImage(skill: Skill.thieving, size: 14),
                              Text(
                                ' ${levelRequirementText(state, action)}',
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
                    final stealth = state.thievingStealth(action);
                    final successChance = thievingSuccessChance(
                      stealth,
                      action.perception,
                    );

                    return Card(
                      margin: const EdgeInsets.only(
                        left: 16,
                        top: 4,
                        bottom: 4,
                      ),
                      color: isSelected ? Style.selectedColorLight : null,
                      child: ListTile(
                        leading: action.media != null
                            ? CachedImage(assetPath: action.media)
                            : null,
                        title: Row(
                          children: [
                            Flexible(child: Text(action.name)),
                            if (isSelected) ...[
                              const SizedBox(width: 8),
                              const Icon(
                                Icons.check_circle,
                                color: Style.selectedColor,
                                size: 20,
                              ),
                            ],
                          ],
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Perception ${action.perception} • '
                              '${progressPercentString(successChance)} '
                              'Success • Max Hit '
                              '${action.maxHit(state.numberMultiplier)}',
                            ),
                            const SizedBox(height: 4),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 320),
                              child: MasteryProgressCell(
                                masteryXp: state
                                    .actionState(action.id)
                                    .masteryXp,
                              ),
                            ),
                          ],
                        ),
                        trailing: OutlinedButton(
                          onPressed: () => _showDrops(context, action),
                          child: const Text('Drops'),
                        ),
                        onTap: () => onSelect(action),
                      ),
                    );
                  }).toList(),
                ),
              const SizedBox(height: 8),
            ],
          );
        }),
      ],
    );
  }
}
