/// Unlock chains: training one skill so another can start (#305).
///
/// Herblore's first potion takes Garum Herb and Potato Seeds. From a fresh
/// state nothing unlocked makes them, so the stage LP for Herblore is
/// infeasible; but Thieving's Merchant (level 31) and Bob the Farmer (39)
/// drop them. The strategic layer handles this by changing what a stage
/// trains: a goal skill that can't train yet is set aside, and the levels
/// that unlock its inputs are trained instead. Once they are reached, the
/// skill comes back into the stage LP.
library;

import 'dart:math';

import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/xp.dart';
import 'package:logic/src/solver/analysis/agility_course.dart';
import 'package:logic/src/solver/analysis/farming_rates.dart';
import 'package:logic/src/solver/analysis/feasibility.dart';
import 'package:logic/src/solver/analysis/stage_lp.dart';
import 'package:logic/src/solver/core/goal.dart';
import 'package:logic/src/state.dart';

/// XP for the next stage toward [goal] when the stage LP can't train every
/// goal skill from [state]: the skills that can train, plus the XP to the
/// levels that unlock inputs for those that can't.
///
/// Returns null when some skill that can't train has no unlock the
/// production graph knows of (an input only combat or Farming makes).
Map<Skill, double>? unblockedXpNeeded(GlobalState state, Goal goal) {
  final needed = xpNeededFor(state, goal);
  final result = <Skill, double>{};
  final unlocks = <Skill, int>{};
  for (final MapEntry(key: skill, value: xp) in needed.entries) {
    if (canStart(state, skill)) {
      result[skill] = xp;
      continue;
    }
    final unlock = unlocksFor(state, skill);
    if (unlock == null) return null;
    for (final MapEntry(key: s, value: level) in unlock.entries) {
      unlocks[s] = max(unlocks[s] ?? 0, level);
    }
  }
  for (final MapEntry(key: skill, value: level) in unlocks.entries) {
    final xp = startXpForLevel(level) - state.skillState(skill).xp;
    if (xp > 0) result[skill] = max(result[skill] ?? 0, xp.toDouble());
  }
  return result.isEmpty ? null : result;
}

/// The cheapest set of levels that lets [skill] start from [state], in XP
/// still to earn: for some action of [skill] unlocked now, a locked producer
/// of each input nothing available makes. Null if no action has one.
Map<Skill, int>? unlocksFor(GlobalState state, Skill skill) {
  Map<Skill, int>? best;
  var bestXp = double.infinity;
  for (final inputs in _startInputs(state, skill)) {
    final needs = <Skill, int>{};
    var possible = true;
    for (final input in inputs) {
      if (_available(state, input, 0)) continue;
      final producer = _nearestLockedProducer(state, input, skill);
      if (producer == null) {
        possible = false;
        break;
      }
      needs[producer.skill] = max(
        needs[producer.skill] ?? 0,
        producer.unlockLevel,
      );
    }
    if (!possible || needs.isEmpty) continue;
    final xp = needs.entries.fold<double>(
      0,
      (total, e) =>
          total + max(0, startXpForLevel(e.value) - state.skillState(e.key).xp),
    );
    if (xp < bestXp) {
      best = needs;
      bestXp = xp;
    }
  }
  return best;
}

/// Whether some action of [skill] unlocked in [state] has every input at
/// hand: banked, bought or made by unlocked actions. A walk of the
/// production graph, far cheaper than asking the stage LP.
bool canStart(GlobalState state, Skill skill) => _startInputs(
  state,
  skill,
).any((inputs) => inputs.every((input) => _available(state, input, 0)));

/// The inputs of each way to train [skill] unlocked in [state]: its
/// unlocked actions, and for Farming the crops it can plant (the seeds).
Iterable<Iterable<MelvorId>> _startInputs(
  GlobalState state,
  Skill skill,
) sync* {
  for (final action in state.registries.actionsForSkill(skill)) {
    if (_unlocked(state, action) && isColumn(state, action)) {
      yield state.effectiveInputs(action).keys;
    }
  }
  if (skill == Skill.farming) {
    for (final crop in plantableCrops(state)) {
      yield [crop.seedId];
    }
  }
}

bool _unlocked(GlobalState state, SkillAction action) =>
    action.unlockLevel <= state.skillState(action.skill).skillLevel;

/// Longest producer chain followed when deciding whether an item is
/// available, as in the stage LP.
const _maxDepth = 3;

/// Whether [state] can get [item] without unlocking anything: in the bank,
/// from the shop, or from an unlocked action whose own inputs are
/// available.
bool _available(GlobalState state, MelvorId item, int depth) {
  if (state.inventory.countById(item) > 0) return true;
  if (buyableSourcesOf(state, item).isNotEmpty) return true;
  if (depth >= _maxDepth) return false;
  return producersOf(state.registries, item).any(
    (p) =>
        _unlocked(state, p) &&
        state
            .effectiveInputs(p)
            .keys
            .every((i) => i != item && _available(state, i, depth + 1)),
  );
}

/// The locked producer of [item] that is cheapest to unlock, in XP, whose
/// own inputs are available now; null if none is. Producers in [blocked]
/// (the skill that can't train) don't count.
SkillAction? _nearestLockedProducer(
  GlobalState state,
  MelvorId item,
  Skill blocked,
) {
  SkillAction? best;
  var bestXp = double.infinity;
  for (final producer in producersOf(state.registries, item)) {
    if (producer.skill == blocked || _unlocked(state, producer)) continue;
    final inputsReady = state
        .effectiveInputs(producer)
        .keys
        .every((i) => _available(state, i, 1));
    if (!inputsReady) continue;
    final xp =
        startXpForLevel(producer.unlockLevel) -
        state.skillState(producer.skill).xp;
    if (xp < bestXp) {
      best = producer;
      bestXp = xp.toDouble();
    }
  }
  return best;
}
