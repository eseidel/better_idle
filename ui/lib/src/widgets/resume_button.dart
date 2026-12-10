import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart' hide Action;
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/skill_image.dart';

/// Something the player was doing that one tap can start again: a skill
/// action, a fight, a dungeon or stronghold run, a slayer area, or an
/// agility course.
@immutable
class ResumeTarget {
  const ResumeTarget._({
    required this.key,
    required this.name,
    required this.skill,
    required this.start,
    this.run,
  });

  factory ResumeTarget._action(Action action) {
    if (action is CombatAction) return ResumeTarget._monster(action);
    return ResumeTarget._(
      key: action.id,
      name: action.name,
      skill: action.skill,
      start: () => ToggleActionAction(action: action),
    );
  }

  factory ResumeTarget._monster(CombatAction monster) => ResumeTarget._(
    key: monster.id,
    name: monster.name,
    skill: Skill.attack,
    start: () => StartCombatAction(combatAction: monster),
  );

  /// What [activity] was doing, or null if it can't be started again from
  /// here (a combat event fight).
  static ResumeTarget? of(Registries registries, ActiveActivity? activity) {
    switch (activity) {
      case null:
        return null;
      case SkillActivity(:final skill, :final actionId):
        return ResumeTarget._action(
          registries.actionById(ActionId(skill.id, actionId)),
        );
      case CookingActivity(:final activeRecipeId):
        return ResumeTarget._action(registries.actionById(activeRecipeId));
      case AgilityActivity(:final obstacleIds):
        final realm = (registries.actionById(obstacleIds.first) as SkillAction)
            .placement
            .realm;
        return ResumeTarget._(
          key: ('agility', realm),
          name: 'Agility course',
          skill: Skill.agility,
          start: () => StartAgilityCourseAction(realm: realm),
        );
      case CombatActivity(:final context):
        return _combat(registries, context);
    }
  }

  static ResumeTarget? _combat(Registries registries, CombatContext context) {
    switch (context) {
      case MonsterCombatContext(:final monsterId):
        return ResumeTarget._monster(registries.combat.monsterById(monsterId));
      case SlayerAreaCombatContext(:final slayerAreaId, :final monsterId):
        final area = registries.slayer.areas.byId(slayerAreaId);
        if (area == null) return null;
        final monster = registries.combat.monsterById(monsterId);
        return ResumeTarget._(
          key: ('slayerArea', area.id, monster.id),
          name: monster.name,
          skill: Skill.attack,
          start: () =>
              StartSlayerAreaCombatAction(area: area, monster: monster),
        );
      case SequenceCombatContext(
        sequenceType: SequenceType.dungeon,
        :final sequenceId,
      ):
        final dungeon = registries.dungeons.byId(sequenceId);
        return ResumeTarget._(
          key: ('dungeon', dungeon.id),
          name: dungeon.name,
          skill: Skill.attack,
          run: dungeon,
          start: () => StartDungeonAction(dungeon: dungeon),
        );
      case SequenceCombatContext(
        sequenceType: SequenceType.stronghold,
        :final sequenceId,
        :final strongholdTier,
      ):
        final stronghold = registries.strongholds.byId(sequenceId);
        return ResumeTarget._(
          key: ('stronghold', stronghold.id, strongholdTier),
          name: stronghold.name,
          skill: Skill.attack,
          run: stronghold,
          start: () => StartStrongholdAction(
            stronghold: stronghold,
            tier: strongholdTier,
          ),
        );
      case SequenceCombatContext(sequenceType: SequenceType.event):
        // An event stage can't be re-entered on its own.
        return null;
    }
  }

  /// Equal for two activities doing the same thing.
  final Object key;

  /// What the button names: the action, monster, dungeon or course.
  final String name;

  /// The skill whose icon the button shows (Attack for combat).
  final Skill skill;

  /// The dungeon or stronghold, when this is a run through one.
  final CombatZone? run;

  /// The action that starts it again, with the same checks and messages as
  /// starting it from its own page.
  final ReduxAction<GlobalState> Function() start;

  /// What the player was doing before the current activity, if it differs
  /// from what is running now.
  static ResumeTarget? forState(GlobalState state) {
    final last = of(state.registries, state.lastActivity);
    if (last == null) return null;
    final current = of(state.registries, state.activeActivity);
    return last.key == current?.key ? null : last;
  }
}

/// An app bar button that starts the player's previous activity again, so
/// going back to it is one tap from any page instead of three (open the
/// menu, pick the skill, tap the action).
class ResumeButton extends StatelessWidget {
  const ResumeButton({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final target = ResumeTarget.forState(state);
    if (target == null || state.isStunned) return const SizedBox.shrink();
    return IconButton(
      tooltip: 'Resume ${target.name}',
      icon: Badge(
        label: const Icon(Icons.play_arrow, size: 10),
        padding: EdgeInsets.zero,
        child: SkillImage(skill: target.skill, size: 24),
      ),
      onPressed: () => context.dispatch(target.start()),
    );
  }
}
