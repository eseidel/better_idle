/// What the strategic layer spends time on: one column of the stage LP,
/// one share of a projected stage, one activity the controller plays.
///
/// Most are a skill action. Agility is different: the game trains it by
/// running the course, completing every built obstacle in slot order, so
/// the course is one planned action of its own, and only once something is
/// built (#1002).
library;

import 'dart:math';

import 'package:logic/src/activity/active_activity.dart';
import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/realm.dart';
import 'package:logic/src/data/registries.dart';
import 'package:logic/src/solver/analysis/estimate_rates.dart' show Rates;
import 'package:logic/src/solver/analysis/feasibility.dart';
import 'package:logic/src/solver/analysis/fight_rates.dart';
import 'package:logic/src/solver/analysis/measured_rates.dart';
import 'package:logic/src/state.dart';
import 'package:meta/meta.dart';

/// Something the strategic layer can spend time on.
@immutable
sealed class PlannedAction {
  const PlannedAction();

  /// A name for plans and logs.
  String get name;

  /// The skill it trains.
  Skill get skill;

  /// Whether [state] can do it: its levels met and anything it needs built.
  bool isUnlocked(GlobalState state);

  /// The items one completion uses from [state].
  Map<MelvorId, int> inputs(GlobalState state);

  /// Mean ticks per completion from [state].
  int meanTicks(GlobalState state);

  /// Expected flows per tick from [state], measured on the engine.
  Rates rates(GlobalState state);

  /// [state] doing it. Throws if it can't start.
  GlobalState start(GlobalState state, {required Random random});

  /// Whether [state] is doing it.
  bool isRunning(GlobalState state);

  /// The action whose mastery its measured rates count, from [state].
  ActionId? masteryAction(GlobalState state);

  @override
  String toString() => name;
}

/// A skill action, done on its own.
@immutable
class PlannedSkillAction extends PlannedAction {
  const PlannedSkillAction(this.action)
    : assert(action is! AgilityObstacle, 'Agility runs the course');

  final SkillAction action;

  @override
  String get name => action.name;

  @override
  Skill get skill => action.skill;

  @override
  bool isUnlocked(GlobalState state) =>
      action.unlockLevel <= state.skillState(action.skill).skillLevel;

  @override
  Map<MelvorId, int> inputs(GlobalState state) => state.effectiveInputs(action);

  @override
  int meanTicks(GlobalState state) => state.meanDurationWithModifiers(action);

  @override
  Rates rates(GlobalState state) =>
      RateOracle.of(state.registries).ratesFor(state, action);

  @override
  GlobalState start(GlobalState state, {required Random random}) =>
      state.startAction(action, random: random);

  @override
  bool isRunning(GlobalState state) => state.currentActionId == action.id;

  @override
  ActionId masteryAction(GlobalState state) => action.id;

  @override
  bool operator ==(Object other) =>
      other is PlannedSkillAction && other.action == action;

  @override
  int get hashCode => action.hashCode;
}

/// Running the Melvor Agility course as built (#1002).
@immutable
class PlannedCourse extends PlannedAction {
  const PlannedCourse();

  @override
  String get name => 'Agility course';

  @override
  Skill get skill => Skill.agility;

  @override
  bool isUnlocked(GlobalState state) =>
      state.agility.course(Realm.melvor).builtObstacles.isNotEmpty;

  @override
  Map<MelvorId, int> inputs(GlobalState state) => const {};

  /// The mean over the built obstacles, so a number of completions spans
  /// the time of that many obstacles.
  @override
  int meanTicks(GlobalState state) => RateOracle.courseObstacleTicks(state);

  @override
  Rates rates(GlobalState state) =>
      RateOracle.of(state.registries).courseRates(state);

  @override
  GlobalState start(GlobalState state, {required Random random}) =>
      state.startAgilityCourse(random: random, realm: Realm.melvor)!;

  @override
  bool isRunning(GlobalState state) => state.activeActivity is AgilityActivity;

  /// Each obstacle has its own mastery. The measurement counts the first
  /// obstacle's, whose mastery band keys the course's rates, so the
  /// projection moves that one.
  @override
  ActionId? masteryAction(GlobalState state) =>
      state.agility.course(Realm.melvor).builtObstacles.firstOrNull;

  @override
  bool operator ==(Object other) => other is PlannedCourse;

  @override
  int get hashCode => (PlannedCourse).hashCode;
}

/// Fighting a monster in an attack style (#1047). The style picks the
/// skill the damage trains; Hitpoints trains in every style.
@immutable
class PlannedFight extends PlannedAction {
  const PlannedFight(this.monster, this.style);

  final CombatAction monster;
  final AttackStyle style;

  @override
  String get name => '${monster.name} (${style.name})';

  @override
  Skill get skill => switch (style) {
    AttackStyle.stab => Skill.attack,
    AttackStyle.slash => Skill.strength,
    AttackStyle.block => Skill.defence,
    AttackStyle.accurate || AttackStyle.rapid => Skill.ranged,
    AttackStyle.longRange => Skill.ranged,
    AttackStyle.standard || AttackStyle.defensive => Skill.magic,
  };

  /// Its area open to [state] (entry requirements, damage type) and no
  /// event locking combat.
  @override
  bool isUnlocked(GlobalState state) {
    final area = state.registries.monsterArea(monster.id.localId);
    return area != null &&
        !state.isCombatLockedByEvent &&
        state.meetsEntryRequirements(area) &&
        state.zoneDamageTypeError(area) == null;
  }

  @override
  Map<MelvorId, int> inputs(GlobalState state) => const {};

  /// About one exchange of blows: a fight has no completions.
  @override
  int meanTicks(GlobalState state) => 30;

  @override
  Rates rates(GlobalState state) =>
      FightRateOracle.of(state.registries).ratesFor(state, monster, style);

  @override
  GlobalState start(GlobalState state, {required Random random}) =>
      state.setAttackStyle(style).startAction(monster, random: random);

  @override
  bool isRunning(GlobalState state) =>
      state.attackStyle == style && state.currentActionId == monster.id;

  @override
  ActionId? masteryAction(GlobalState state) => null;

  @override
  bool operator ==(Object other) =>
      other is PlannedFight && other.monster == monster && other.style == style;

  @override
  int get hashCode => Object.hash(monster, style);
}

/// The melee styles and the skill each trains.
const Map<Skill, AttackStyle> _meleeStyles = {
  Skill.attack: AttackStyle.stab,
  Skill.strength: AttackStyle.slash,
  Skill.defence: AttackStyle.block,
};

/// The style to train Hitpoints in: every style earns it in proportion to
/// damage, so the one that trains the lower of Attack (accuracy) and
/// Strength (max hit), which raises damage most.
AttackStyle _hitpointsStyle(GlobalState state) =>
    state.skillState(Skill.attack).skillLevel <
        state.skillState(Skill.strength).skillLevel
    ? AttackStyle.stab
    : AttackStyle.slash;

/// How far above the player's combat level a monster may be and still be
/// worth measuring. Fights well above it mostly end in deaths.
const _fightLevelMargin = 5;

/// How many of the weakest monsters, and of the strongest under the cap,
/// [monstersToFight] keeps. Each is a measurement at every level, so
/// the list stays short.
const _weakestFights = 3;
const _strongestFights = 3;

/// The monsters worth fighting from [state]: in plain combat areas (not
/// slayer areas or dungeons), the weakest few (a fresh player's only
/// fights) and the strongest few up to a little above the player's combat
/// level (more HP per kill wastes less time on respawns).
List<CombatAction> monstersToFight(GlobalState state) {
  final monsters = _plainAreaMonsters(state.registries);
  final cap = state.combatLevel + _fightLevelMargin;
  final underCap = monsters.takeWhile((m) => m.combatLevel <= cap).toList();
  return {
    ...monsters.take(_weakestFights),
    ...underCap.skip(max(0, underCap.length - _strongestFights)),
  }.toList();
}

final _plainMonsters = Expando<List<CombatAction>>();

/// The monsters of the plain combat areas, weakest first.
List<CombatAction> _plainAreaMonsters(Registries registries) =>
    _plainMonsters[registries] ??= <CombatAction>{
      for (final area in registries.combatAreas.all)
        for (final id in area.monsterIds) registries.combat.monsterById(id),
    }.toList()..sort((a, b) => a.combatLevel.compareTo(b.combatLevel));

/// The planned actions that train [skill] from [state], locked or not:
/// the course for Agility once something is built, melee fights for the
/// melee skills and Hitpoints, else [skill]'s actions.
Iterable<PlannedAction> plannedActionsFor(GlobalState state, Skill skill) {
  if (skill == Skill.agility) {
    const course = PlannedCourse();
    return [if (course.isUnlocked(state)) course];
  }
  final styles = switch (skill) {
    Skill.hitpoints => [_hitpointsStyle(state)],
    _ => [?_meleeStyles[skill]],
  };
  if (styles.isNotEmpty) {
    return [
      for (final monster in monstersToFight(state))
        for (final style in styles) PlannedFight(monster, style),
    ];
  }
  return state.registries.actionsForSkill(skill).map(PlannedSkillAction.new);
}

/// The planned actions that make [itemId] ([producersOf]), lowest unlock
/// level first.
Iterable<PlannedAction> plannedProducersOf(
  GlobalState state,
  MelvorId itemId,
) => producersOf(state.registries, itemId).map(PlannedSkillAction.new);
