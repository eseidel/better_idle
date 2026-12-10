import 'package:collection/collection.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart' hide Action;
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/widgets/action_display_parts.dart';
import 'package:ui/src/widgets/action_grid.dart' show levelRequirementText;
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/game_scaffold.dart';
import 'package:ui/src/widgets/item_image.dart';
import 'package:ui/src/widgets/mastery_pool.dart';
import 'package:ui/src/widgets/realm_selector.dart';
import 'package:ui/src/widgets/remembered_view.dart';
import 'package:ui/src/widgets/skill_action_display.dart';
import 'package:ui/src/widgets/skill_fab.dart';
import 'package:ui/src/widgets/skill_image.dart';
import 'package:ui/src/widgets/skill_overflow_menu.dart';
import 'package:ui/src/widgets/skill_progress.dart';
import 'package:ui/src/widgets/style.dart';

class FishingPage extends StatefulWidget {
  const FishingPage({super.key});

  @override
  State<FishingPage> createState() => _FishingPageState();
}

class _FishingPageState extends State<FishingPage> {
  final _collapsed = CollapsedSections(preferenceKey: 'fishingCollapsed');
  final _scrollController = RememberedScrollController(
    preferenceKey: 'fishingScroll',
  );

  @override
  void dispose() {
    _scrollController.dispose();
    _collapsed.dispose();
    super.dispose();
  }

  Realm? _realm;

  @override
  Widget build(BuildContext context) {
    const skill = Skill.fishing;
    final state = context.state;
    final skillState = state.skillState(skill);
    final skillLevel = skillState.skillLevel;
    final registries = state.registries;
    final realms = state.realmsForSkill(skill);
    final realm = _realm ??= initialRealm(state, skill);

    // The fishing actions of the realm shown.
    final fishingActions = registries.fishing.actions
        .where((a) => a.placement.realm == realm)
        .toList();

    // The fishing areas of the realm shown.
    final fishingAreas = registries.fishingAreas.where((a) => a.realm == realm);

    // Default to first unlocked action if none selected.
    final unlockedActions = fishingActions
        .where(state.meetsLevelRequirements)
        .toList();

    // Try to restore the last selected action from persisted state,
    // falling back to the currently active action if none saved.
    final savedActionId =
        state.selectedSkillAction(skill) ?? state.currentActionId?.localId;
    FishingAction? savedAction;
    if (savedActionId != null) {
      savedAction = fishingActions.cast<FishingAction?>().firstWhere(
        (a) => a?.id.localId == savedActionId,
        orElse: () => null,
      );
    }

    // Use saved action if available, otherwise default to first unlocked action
    final selectedAction =
        savedAction ??
        (unlockedActions.isNotEmpty ? unlockedActions.first : null);

    // Group actions by area, filtering out areas that are not visible.
    final actionsByArea = <FishingArea, List<FishingAction>>{};
    for (final area in fishingAreas) {
      // Skip areas that are not visible (secret or require specific items)
      if (!state.isFishingAreaVisible(area)) {
        continue;
      }
      final actionsInArea = <FishingAction>[];
      for (final fishId in area.fishIDs) {
        final action = fishingActions.firstWhereOrNull(
          (a) => a.id.localId == fishId,
        );
        if (action != null) {
          actionsInArea.add(action);
        }
      }
      if (actionsInArea.isNotEmpty) {
        actionsByArea[area] = actionsInArea;
      }
    }

    return GameScaffold(
      title: const Text('Fishing'),
      actions: const [SkillOverflowMenu(skill: skill)],
      floatingActionButton: const SkillFab(skill: skill),
      body: Column(
        children: [
          RealmSelector(
            skill: skill,
            realms: realms,
            selected: realm,
            onChanged: (realm) => setState(() => _realm = realm),
          ),
          SkillProgress(skillState: skillState, realm: realm, skill: skill),
          MasteryPoolProgress(skill: skill, realm: realm),
          Expanded(
            child: SingleChildScrollView(
              controller: _scrollController,
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  if (selectedAction != null)
                    SkillActionDisplay(
                      action: selectedAction,
                      skill: skill,
                      skillLevel: skillLevel,
                      headerText: 'Fishing',
                      buttonText: 'Fish',
                      showInputsOutputs: false,
                      durationBuilder: (action) {
                        final fishingAction = action as FishingAction;
                        final min = _formatDuration(fishingAction.minDuration);
                        final max = _formatDuration(fishingAction.maxDuration);
                        final durationText = fishingAction.isFixedDuration
                            ? min
                            : '$min - $max';
                        return Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(Icons.access_time, size: 16),
                            const SizedBox(width: 4),
                            Text(durationText),
                          ],
                        );
                      },
                      onStart: () {
                        context.dispatch(
                          ToggleActionAction(action: selectedAction),
                        );
                      },
                    )
                  else
                    _NoUnlockedActionsDisplay(skillLevel: skillLevel),
                  const SizedBox(height: 24),
                  _ActionList(
                    actionsByArea: actionsByArea,
                    selectedAction: selectedAction,
                    skillLevel: skillLevel,
                    collapsed: _collapsed,
                    onSelect: (action) {
                      context.dispatch(
                        SetSelectedSkillAction(
                          skill: skill,
                          actionId: action.id.localId,
                        ),
                      );
                    },
                    onStart: (action) {
                      context
                        ..dispatch(
                          SetSelectedSkillAction(
                            skill: skill,
                            actionId: action.id.localId,
                          ),
                        )
                        ..dispatch(ToggleActionAction(action: action));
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

String _formatDuration(Duration d) {
  final seconds = d.inMilliseconds / 1000;
  // Round to at most 2 decimal places.
  final roundedSeconds = (seconds * 100).round() / 100;
  // Don't show the decimal point if it's a whole number.
  if (roundedSeconds % 1 == 0) {
    return '${roundedSeconds.toInt()}s';
  }
  return '${roundedSeconds}s';
}

class _NoUnlockedActionsDisplay extends StatelessWidget {
  const _NoUnlockedActionsDisplay({required this.skillLevel});

  final int skillLevel;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Style.cellBackgroundColorLocked,
        border: Border.all(color: Style.textColorSecondary),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        children: [
          const Icon(Icons.lock, size: 48, color: Style.textColorSecondary),
          const SizedBox(height: 8),
          const Text('No fishing actions unlocked yet'),
          Text('Current level: $skillLevel'),
        ],
      ),
    );
  }
}

class _ActionList extends StatelessWidget {
  const _ActionList({
    required this.actionsByArea,
    required this.selectedAction,
    required this.skillLevel,
    required this.collapsed,
    required this.onSelect,
    required this.onStart,
  });

  final Map<FishingArea, List<FishingAction>> actionsByArea;
  final FishingAction? selectedAction;
  final int skillLevel;
  final CollapsedSections collapsed;
  final void Function(FishingAction) onSelect;

  /// Selects and toggles a fish from its row's play button.
  final void Function(FishingAction) onStart;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: collapsed,
    builder: (context, _) => _buildList(context),
  );

  Widget _buildList(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Fishing Spots',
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
                      Expanded(
                        child: Text(
                          area.name,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                      ),
                      if (actions.isNotEmpty)
                        _AreaChances(
                          // The chances can depend on the fish
                          // (Fishing.getAreaChances queries the area's
                          // selected fish).
                          action: actions.firstWhere(
                            (a) => a.id == selectedAction?.id,
                            orElse: () => actions.first,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              // Actions list (if not collapsed)
              if (!isCollapsed)
                ...actions.map((action) {
                  final isSelected = action.id == selectedAction?.id;
                  final isUnlocked = context.state.meetsLevelRequirements(
                    action,
                  );
                  final durationText = action.isFixedDuration
                      ? _formatDuration(action.minDuration)
                      : '${_formatDuration(action.minDuration)} - '
                            '${_formatDuration(action.maxDuration)}';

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
                            const SkillImage(skill: Skill.fishing, size: 14),
                            Text(
                              ' ${levelRequirementText(context.state, action)}',
                              style: const TextStyle(
                                color: Style.textColorSecondary,
                              ),
                            ),
                          ],
                        ),
                        onTap: () => onSelect(action),
                      ),
                    );
                  }

                  final productItem = context.state.registries.items.byId(
                    action.productId,
                  );
                  return Card(
                    margin: const EdgeInsets.only(left: 16, top: 4, bottom: 4),
                    color: isSelected ? Style.selectedColorLight : null,
                    child: ListTile(
                      leading: ItemImage(item: productItem),
                      title: Text(action.name),
                      subtitle: Text(
                        'Lvl ${action.unlockLevel} • $durationText',
                      ),
                      trailing: ActionRowTrailing(
                        action: action,
                        isSelected: isSelected,
                        onStart: () => onStart(action),
                      ),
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

class _AreaChances extends StatelessWidget {
  const _AreaChances({required this.action});

  final FishingAction action;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    // What a catch can be, with the player's modifiers, as the tick loop
    // rolls it.
    final chances = fishingCatchChances(
      action,
      state.createActionModifierProvider(
        action,
        conditionContext: ConditionContext.empty, // UI display only.
        consumesOnType: null,
      ),
    );
    final parts = <String>[
      'Fish: ${percentToString(chances.fish)}',
      if (chances.junk > 0) 'Junk: ${percentToString(chances.junk)}',
      if (chances.special > 0) 'Special: ${percentToString(chances.special)}',
    ];

    return Text(
      parts.join(' • '),
      style: TextStyle(fontSize: 12, color: Style.fishingAreaSelectedColor),
    );
  }
}
