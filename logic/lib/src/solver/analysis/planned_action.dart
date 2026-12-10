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
import 'package:logic/src/solver/analysis/estimate_rates.dart' show Rates;
import 'package:logic/src/solver/analysis/feasibility.dart';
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

/// The planned actions that train [skill] from [state], locked or not:
/// the course for Agility once something is built, else [skill]'s actions.
Iterable<PlannedAction> plannedActionsFor(GlobalState state, Skill skill) {
  if (skill == Skill.agility) {
    const course = PlannedCourse();
    return [if (course.isUnlocked(state)) course];
  }
  return state.registries.actionsForSkill(skill).map(PlannedSkillAction.new);
}

/// The planned actions that make [itemId] ([producersOf]), lowest unlock
/// level first.
Iterable<PlannedAction> plannedProducersOf(
  GlobalState state,
  MelvorId itemId,
) => producersOf(state.registries, itemId).map(PlannedSkillAction.new);
