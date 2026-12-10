/// The stage linear program: how to split time between the actions unlocked
/// now to earn some XP (and GP) fastest, at rates measured on the engine.
///
/// [SkillGoalLp] answers "how fast could this goal ever go" with optimistic
/// rates and every unlock; this answers "how fast does it go from here with
/// what is owned now", which is what choosing the next activity and scoring
/// an investment need (doc/solver/redesign.md, sections 3 and 5).
///
/// Columns are the unlocked actions of the skills that need XP, plus the
/// unlocked actions that make their inputs, found through the production
/// graph ([producersOf]: outputs and drops, so thieving the Merchant counts
/// as a source of herbs). When GP is needed, each item an action makes also
/// gets a sell column. Rows are XP needed per skill, one balance row per
/// item used or sold (made plus banked covers used plus sold), and a GP row:
///
///     minimize   sum_a t_a + eps * sum_j s_j
///     subject to sum_a t_a * xp_ai                    >= xp needed_i
///                sum_a t_a * (made_aj - used_aj) - s_j >= -banked_j
///                sum_a t_a * gp_a + sum_j s_j * price_j >= gp needed - gp
///
/// Selling is instant in the game, so a sell column costs only `eps`.
library;

import 'dart:math';

import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/solver/analysis/estimate_rates.dart' show Rates;
import 'package:logic/src/solver/analysis/feasibility.dart';
import 'package:logic/src/solver/analysis/measured_rates.dart';
import 'package:logic/src/solver/analysis/skill_goal_lp.dart' show SkillGoalLp;
import 'package:logic/src/solver/core/goal.dart';
import 'package:logic/src/solver/lp/covering_lp.dart';
import 'package:logic/src/state.dart';
import 'package:meta/meta.dart';

/// The optimum of a [solveStageLp] program.
@immutable
class StageLpSolution {
  const StageLpSolution({
    required this.ticks,
    required this.ticksByAction,
    required this.sold,
    required this.ticksPerXp,
    required this.ticksPerGp,
  });

  /// Ticks to earn everything asked, at the measured rates.
  final double ticks;

  /// Ticks spent on each action; actions with no time are absent. This is
  /// the time share that guides which activities a plan should try.
  final Map<SkillAction, double> ticksByAction;

  /// Items sold toward the GP row, by count.
  final Map<MelvorId, double> sold;

  /// Shadow price of each skill's XP: ticks saved per XP no longer needed.
  final Map<Skill, double> ticksPerXp;

  /// Shadow price of GP: ticks saved per GP no longer needed; zero when no
  /// GP was asked for.
  final double ticksPerGp;
}

/// Cost of selling one item: selling takes no game time, but a sell column
/// needs a positive cost for the covering LP.
const _sellCost = 1e-6;

/// Longest producer chain followed from an action that earns XP.
const _maxChainDepth = 3;

/// XP still needed in each skill of [goal] from [state], for [solveStageLp].
Map<Skill, double> xpNeededFor(GlobalState state, Goal goal) => {
  for (final g in switch (goal) {
    ReachSkillLevelGoal() => [goal],
    MultiSkillGoal(:final subgoals) => subgoals,
    ReachGpGoal() => const <ReachSkillLevelGoal>[],
  })
    if (g.remaining(state) > 0) g.skill: g.remaining(state),
};

/// Solves the stage program from [state] for [xpNeeded] XP per skill and
/// [gpNeeded] GP in hand (counting the GP the state already has), without
/// the actions in [exclude].
///
/// Returns null when the actions unlocked now can't earn it: a skill with no
/// unlocked action, or an input that nothing unlocked makes or the bank
/// holds too little of.
StageLpSolution? solveStageLp(
  GlobalState state, {
  Map<Skill, double> xpNeeded = const {},
  int gpNeeded = 0,
  Set<SkillAction> exclude = const {},
}) {
  final oracle = RateOracle.of(state.registries);
  final gpShort = max(0, gpNeeded - state.gp);
  final skills = [
    for (final MapEntry(:key, :value) in xpNeeded.entries)
      if (value > 0) key,
  ];
  if (skills.isEmpty && gpShort == 0) {
    return const StageLpSolution(
      ticks: 0,
      ticksByAction: {},
      sold: {},
      ticksPerXp: {},
      ticksPerGp: 0,
    );
  }

  // Columns: unlocked actions and the unlocked producers of their inputs.
  final rates = <SkillAction, Rates>{};
  bool unlocked(SkillAction a) =>
      a.unlockLevel <= state.skillState(a.skill).skillLevel;
  void add(SkillAction action, int depth) {
    if (!unlocked(action) ||
        rates.containsKey(action) ||
        exclude.contains(action)) {
      return;
    }
    final r = oracle.ratesFor(state, action);
    if (r.xpPerTickBySkill.isEmpty && r.itemFlowsPerTick.isEmpty) return;
    rates[action] = r;
    if (depth >= _maxChainDepth) return;
    for (final input in r.itemsConsumedPerTick.keys) {
      for (final producer in producersOf(state.registries, input)) {
        add(producer, depth + 1);
      }
    }
  }

  for (final skill in skills) {
    for (final action in state.registries.actionsForSkill(skill)) {
      add(action, 0);
    }
  }
  // With GP to earn, anything that pays is a candidate, not only the
  // goal's skills: thieving or selling another skill's output may fund a
  // purchase faster.
  if (gpShort > 0) {
    for (final skill in Skill.values) {
      for (final action in state.registries.actionsForSkill(skill)) {
        add(action, _maxChainDepth);
      }
    }
  }
  final actions = rates.keys.toList();

  final sellable = <MelvorId>{
    if (gpShort > 0)
      for (final r in rates.values)
        for (final id in r.itemFlowsPerTick.keys)
          if (state.registries.items.byId(id).sellsFor > 0) id,
  }.toList();
  final items = <MelvorId>{
    for (final r in rates.values) ...r.itemsConsumedPerTick.keys,
    ...sellable,
  }.toList();

  final rows = <List<double>>[];
  final demands = <double>[];
  for (final skill in skills) {
    rows.add([
      for (final a in actions) rates[a]!.xpPerTickBySkill[skill] ?? 0,
      for (final _ in sellable) 0,
    ]);
    demands.add(xpNeeded[skill]!);
  }
  for (final item in items) {
    rows.add([
      for (final a in actions)
        (rates[a]!.itemFlowsPerTick[item] ?? 0) -
            (rates[a]!.itemsConsumedPerTick[item] ?? 0),
      for (final s in sellable)
        if (s == item) -1 else 0,
    ]);
    demands.add(-state.inventory.countById(item).toDouble());
  }
  if (gpShort > 0) {
    rows.add([
      for (final a in actions) rates[a]!.directGpPerTick,
      for (final s in sellable)
        state.registries.items.byId(s).sellsFor.toDouble(),
    ]);
    demands.add(gpShort.toDouble());
  }

  final result = solveCoveringLp(
    costs: [for (final _ in actions) 1, for (final _ in sellable) _sellCost],
    rows: rows,
    demands: demands,
  );
  return switch (result) {
    CoveringLpInfeasible() => null,
    CoveringLpSolution(:final allocation, :final shadowPrices) =>
      StageLpSolution(
        ticks: [
          for (var j = 0; j < actions.length; j++) allocation[j],
        ].fold(0, (a, b) => a + b),
        ticksByAction: {
          for (var j = 0; j < actions.length; j++)
            if (allocation[j] > _minShare) actions[j]: allocation[j],
        },
        sold: {
          for (var j = 0; j < sellable.length; j++)
            if (allocation[actions.length + j] > 0)
              sellable[j]: allocation[actions.length + j],
        },
        ticksPerXp: {
          for (var i = 0; i < skills.length; i++) skills[i]: shadowPrices[i],
        },
        ticksPerGp: gpShort > 0 ? shadowPrices.last : 0,
      ),
  };
}

/// Allocations below this many ticks are numerical noise, not a share.
const _minShare = 1e-6;
