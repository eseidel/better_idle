/// Agility in the solver: the course is the action (#1002).
///
/// The game trains Agility one way: build obstacles into the course, then
/// run it, completing every built obstacle in slot order
/// (`GlobalState.startAgilityCourse`). An obstacle is not an action of its
/// own, so the stage LP has one Agility column, the course, and only once
/// something is built. Building is an investment the strategic layer plans
/// (`CourseInvestment`).
///
/// Columns are [SkillAction]s, so the course's first built obstacle, its
/// lead, stands for running the course: the rate oracle measures the whole
/// course for it (the course is in its `RateKey`), and the controller
/// starts the course for it. [startPlannedAction] and [isDoing] are where
/// that is decided, so the rest of the solver treats a column as a column.
library;

import 'dart:math';

import 'package:logic/src/activity/active_activity.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/realm.dart';
import 'package:logic/src/state.dart';

/// The obstacle that stands for running [state]'s Melvor course: its first
/// built obstacle, or null when nothing is built.
AgilityObstacle? courseLead(GlobalState state) {
  final built = state.agility.course(Realm.melvor).builtObstacles;
  if (built.isEmpty) return null;
  return state.registries.agility.byId(built.first.localId);
}

/// Whether [action] can be a column of the solver's plans from [state]:
/// every skill action but an obstacle that doesn't lead the course.
bool isColumn(GlobalState state, SkillAction action) =>
    action is! AgilityObstacle || action == courseLead(state);

/// [state] doing [action]: for the course's lead, running the course.
/// Throws if it can't start.
GlobalState startPlannedAction(
  GlobalState state,
  SkillAction action, {
  required Random random,
}) {
  if (action is! AgilityObstacle) {
    return state.startAction(action, random: random);
  }
  if (action != courseLead(state)) {
    throw ArgumentError.value(action.name, 'action', 'does not lead a course');
  }
  return state.startAgilityCourse(random: random, realm: Realm.melvor)!;
}

/// Whether [state] is doing [action]: for the course's lead, running any
/// obstacle of the course.
bool isDoing(GlobalState state, SkillAction action) => action is AgilityObstacle
    ? state.activeActivity is AgilityActivity
    : state.currentActionId == action.id;

/// The mean ticks of one completion of [action]: for the course's lead, the
/// mean over the course's obstacles, so a number of completions spans the
/// same time as that many obstacles of the course.
int meanPlannedDuration(GlobalState state, SkillAction action) {
  if (action is! AgilityObstacle) {
    return state.meanDurationWithModifiers(action);
  }
  final built = state.agility.course(Realm.melvor).builtObstacles;
  if (built.isEmpty) return state.meanDurationWithModifiers(action);
  final total = built.fold<int>(
    0,
    (sum, id) =>
        sum +
        state.meanDurationWithModifiers(
          state.registries.agility.byId(id.localId)!,
        ),
  );
  return max(1, total ~/ built.length);
}
