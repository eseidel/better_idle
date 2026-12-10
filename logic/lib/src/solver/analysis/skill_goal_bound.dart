/// Admissible lower bound on the ticks to reach skill-level goals.
///
/// No plan can reach the goal faster, so a plan's ticks over this bound say
/// how far from optimal it could be. The bound is built once from the goal,
/// not per state, so it is cheap to evaluate and consistent (it only shrinks
/// as XP is earned).
///
/// It is not the search heuristic. Searching with it, plain or weighted
/// (w = 1.5 to 3), expanded thousands of nodes and tens of seconds where the
/// current inadmissible heuristic takes tens of nodes (Smithing 30: 4,000+
/// nodes vs 25; WC 50 + FM 50 hit the 20,000-node cap at w = 1.5). The
/// search's state space has too many near-equivalent states for a loose
/// bound to prune; see doc/solver/redesign.md.
///
/// ## What it assumes, to stay optimistic
///
/// - Every action of a goal skill unlocked below its target level is
///   available now, so later, faster actions count from the start.
/// - Every tool upgrade whose skill requirement the target level meets is
///   owned, whatever it costs.
/// - Producers of inputs are not level-gated, and each input comes from its
///   fastest producer (a chain like ore -> bar -> dagger is followed).
/// - Thieving succeeds as often as it would at the target level with full
///   mastery.
///
/// It ignores mastery and other modifiers that speed actions up, so it is
/// admissible for the solver's action model only up to those.
///
/// ## Multi-skill goals
///
/// Summing per-skill times double-counts activities that train two goal
/// skills at once (cutting logs for Firemaking also trains Woodcutting).
/// Instead, for weights w_i = 1 / r_i (r_i the best XP rate for skill i):
///
///     T >= sum_i(R_i / r_i) / max_a sum_i(x_ai / r_i)
///
/// where R_i is the XP remaining and x_ai the XP per tick activity a earns
/// in skill i. This is the weighted form of "no activity earns more than its
/// rate", so it is a valid lower bound; when no activity trains two goal
/// skills the denominator is 1 and it is the plain sum. The bound is the
/// larger of that and the slowest single skill.
library;

import 'dart:math';

import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/registries.dart';
import 'package:logic/src/solver/core/goal.dart';
import 'package:logic/src/state.dart';
import 'package:logic/src/tick.dart';
import 'package:logic/src/types/stunned.dart';
import 'package:meta/meta.dart';

/// XP per tick an activity earns in each goal skill.
typedef XpVector = Map<Skill, double>;

/// Admissible lower bound on ticks to reach a set of skill-level targets.
@immutable
class SkillGoalBound {
  /// Builds the bound for [subgoals] over [registries].
  factory SkillGoalBound(
    Registries registries,
    List<ReachSkillLevelGoal> subgoals,
  ) {
    final model = _ActivityModel(registries, {
      for (final g in subgoals) g.skill: g.targetLevel,
    });
    final activities = model.activities().toList();

    final bestRates = <Skill, double>{
      for (final g in subgoals)
        g.skill: activities.fold(0, (best, a) => max(best, a[g.skill] ?? 0)),
    };

    // max over activities of sum_i(x_ai / r_i): how many skills' worth of
    // best-rate XP one activity can earn at once. At least 1 when any skill
    // has a rate (that skill's best activity scores 1).
    var overlap = 0.0;
    for (final activity in activities) {
      var score = 0.0;
      for (final MapEntry(key: skill, value: xp) in activity.entries) {
        final rate = bestRates[skill] ?? 0;
        if (rate > 0) score += xp / rate;
      }
      overlap = max(overlap, score);
    }
    return SkillGoalBound._(subgoals, bestRates, overlap);
  }

  const SkillGoalBound._(this.subgoals, this.bestRates, this.overlap);

  /// The bound for [goal], or null for goals it doesn't cover (GP goals).
  static SkillGoalBound? forGoal(Registries registries, Goal goal) {
    final subgoals = switch (goal) {
      ReachSkillLevelGoal() => [goal],
      MultiSkillGoal(:final subgoals) => subgoals,
      ReachGpGoal() => null,
    };
    return subgoals == null ? null : SkillGoalBound(registries, subgoals);
  }

  /// The skill targets this bound covers.
  final List<ReachSkillLevelGoal> subgoals;

  /// Best XP per tick reachable in each goal skill before its target.
  final Map<Skill, double> bestRates;

  /// The most best-rate-equivalents any single activity earns at once.
  final double overlap;

  /// Lower bound on ticks from [state] to every target.
  ///
  /// A skill with no rate contributes nothing; the feasibility check rejects
  /// such goals before the search.
  int ticks(GlobalState state) {
    var slowest = 0.0;
    var total = 0.0;
    for (final goal in subgoals) {
      final remaining = goal.remaining(state);
      final rate = bestRates[goal.skill] ?? 0;
      if (remaining <= 0 || rate <= 0) continue;
      final skillTicks = remaining / rate;
      slowest = max(slowest, skillTicks);
      total += skillTicks;
    }
    if (overlap > 1) total /= overlap;
    return max(slowest, total).ceil();
  }
}

/// The activities the bound considers and the XP each earns per tick.
class _ActivityModel {
  _ActivityModel(this.registries, this.targets);

  final Registries registries;

  /// Target level for each goal skill.
  final Map<Skill, int> targets;

  /// Level cap for unlocks and tools: the target for a goal skill (actions
  /// at the target itself earn nothing toward it), else no cap.
  int _cap(Skill skill) => targets[skill] ?? 100;

  /// XP-per-tick vectors for every goal-skill action usable before target.
  Iterable<XpVector> activities() sync* {
    for (final MapEntry(key: skill, value: target) in targets.entries) {
      for (final action in registries.actionsForSkill(skill)) {
        if (action.unlockLevel >= target) continue;
        final cycle = _cycle(action, depth: 0);
        if (cycle == null || cycle.ticks <= 0) continue;
        yield {
          for (final MapEntry(key: s, value: xp) in cycle.xp.entries)
            if (targets.containsKey(s)) s: xp / cycle.ticks,
        };
      }
    }
  }

  /// Ticks and XP for one run of [action] including producing its inputs,
  /// or null if an input has no producer within the search depth.
  _Cycle? _cycle(SkillAction action, {required int depth}) {
    final ticks = _actionTicks(action);
    final chance = _successChance(action);
    if (ticks <= 0 || chance <= 0) return null;
    // XP comes per success; ticks / chance is the expected ticks per success.
    final xp = <Skill, double>{action.skill: action.xp.toDouble()};
    var total = ticks / chance;
    for (final MapEntry(key: itemId, value: count)
        in action.recipe.inputs.entries) {
      final unit = _unitCost(itemId, depth: depth + 1);
      if (unit == null) return null;
      total += unit.ticks * count;
      for (final MapEntry(key: s, value: x) in unit.xp.entries) {
        xp[s] = (xp[s] ?? 0) + x * count;
      }
    }
    return _Cycle(total, xp);
  }

  /// The fastest way to make one [itemId], or null if nothing makes it.
  _Cycle? _unitCost(MelvorId itemId, {required int depth}) {
    if (depth > _maxChainDepth) return null;
    _Cycle? best;
    for (final producer in _producers(itemId)) {
      final made = producer.recipe.outputs[itemId] ?? 0;
      if (made <= 0) continue;
      final cycle = _cycle(producer, depth: depth);
      if (cycle == null) continue;
      final perUnit = cycle.scaled(1 / made);
      if (best == null || perUnit.ticks < best.ticks) best = perUnit;
    }
    return best;
  }

  static const _maxChainDepth = 3;

  late final Map<MelvorId, List<SkillAction>> _producerIndex = () {
    final index = <MelvorId, List<SkillAction>>{};
    for (final skill in Skill.values) {
      for (final action in registries.actionsForSkill(skill)) {
        for (final itemId in action.recipe.outputs.keys) {
          index.putIfAbsent(itemId, () => []).add(action);
        }
      }
    }
    return index;
  }();

  List<SkillAction> _producers(MelvorId itemId) =>
      _producerIndex[itemId] ?? const [];

  /// Mean ticks per action with the best tools the cap allows.
  double _actionTicks(SkillAction action) {
    final base = ticksFromDuration(action.meanDuration).toDouble();
    return base * (1 + _bestToolModifier(action.skill));
  }

  /// Sum of the skill-interval modifiers (negative percent) of every shop
  /// upgrade for [skill] whose requirement on that skill the cap meets.
  double _bestToolModifier(Skill skill) {
    final shop = registries.shop;
    var total = 0;
    for (final purchase in shop.purchasesAffectingSkill(skill)) {
      final needs = shop
          .skillLevelRequirements(purchase)
          .where((r) => r.skill == skill)
          .fold(0, (level, r) => max(level, r.level));
      if (needs >= _cap(skill)) continue;
      total += purchase.contains.modifiers.skillIntervalForSkill(skill.id);
    }
    return total / 100.0;
  }

  /// Chance an action completes; below 1 only for Thieving, where a failure
  /// also costs the stun. Folded into ticks: expected ticks per success.
  double _successChance(SkillAction action) {
    if (action is! ThievingAction) return 1;
    final level = min(_cap(Skill.thieving) - 1, 99);
    final success = thievingSuccessChance(
      calculateStealth(level, 99),
      action.perception,
    );
    if (success <= 0) return 0;
    // Expected ticks per success = (duration + failure * stun) / success,
    // expressed as an effective success chance on the duration alone.
    final duration = _actionTicks(action);
    final failure = 1 - success;
    return success * duration / (duration + failure * stunnedDurationTicks);
  }
}

/// Ticks and XP for producing something once.
@immutable
class _Cycle {
  const _Cycle(this.ticks, this.xp);

  final double ticks;
  final Map<Skill, double> xp;

  _Cycle scaled(double factor) => _Cycle(ticks * factor, {
    for (final MapEntry(key: s, value: x) in xp.entries) s: x * factor,
  });
}
