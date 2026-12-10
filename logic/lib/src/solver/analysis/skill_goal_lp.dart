/// The skill-goal linear program: how to split time between activities to
/// reach skill levels fastest, under [OptimisticRates].
///
/// Columns are actions: every goal-skill action unlocked below its target,
/// plus the actions that make their inputs (followed a few steps up the
/// chain). Rows are XP still needed in each goal skill, and one balance row
/// per input item (what is made, plus what is banked, covers what is used).
///
///     minimize   sum_a t_a
///     subject to sum_a t_a * xp_ai              >= remaining XP_i
///                sum_a t_a * (made_aj - used_aj) >= -banked_j
///
/// Its optimum is an admissible lower bound on ticks to the goal. An
/// activity's XP and its inputs' producers are separate columns, so shared
/// work (logs cut for Firemaking also train Woodcutting) is counted once and
/// inputs must be made or banked. The
/// optimal time per action is a guide to how a plan should split its time.
/// See doc/solver/redesign.md, section 3.
library;

import 'dart:math';

import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/registries.dart';
import 'package:logic/src/solver/analysis/optimistic_rates.dart';
import 'package:logic/src/solver/core/goal.dart';
import 'package:logic/src/solver/lp/covering_lp.dart';
import 'package:logic/src/state.dart';
import 'package:meta/meta.dart';

/// One action's per-tick flows in the program.
@immutable
class _Column {
  const _Column(this.action, this.xpPerTick, this.itemsPerTick);

  final SkillAction action;

  /// XP per tick in each goal skill.
  final Map<Skill, double> xpPerTick;

  /// Net items per tick: positive made, negative used.
  final Map<MelvorId, double> itemsPerTick;
}

/// The optimum of the skill-goal program from one state.
@immutable
class SkillGoalLpSolution {
  const SkillGoalLpSolution({
    required this.ticks,
    required this.ticksByAction,
    required this.ticksPerXp,
  });

  /// Lower bound on ticks to reach every target, rounded up.
  final int ticks;

  /// Ticks the optimum spends on each action; actions it skips are absent.
  final Map<SkillAction, double> ticksByAction;

  /// Shadow price of each goal skill's XP: ticks the optimum would save per
  /// XP it no longer needed.
  final Map<Skill, double> ticksPerXp;
}

/// The skill-goal program for a fixed set of targets.
///
/// The columns depend only on the targets, so build this once per goal and
/// call [solve] for each state.
class SkillGoalLp {
  /// Builds the program for [subgoals] over [registries].
  factory SkillGoalLp(
    Registries registries,
    List<ReachSkillLevelGoal> subgoals,
  ) {
    final rates = OptimisticRates(registries, {
      for (final g in subgoals) g.skill: g.targetLevel,
    });
    final actions = <SkillAction>{};
    void addWithProducers(SkillAction action, int depth) {
      if (!actions.add(action) || depth >= _maxChainDepth) return;
      for (final input in action.recipe.inputs.keys) {
        for (final producer in rates.producers(input)) {
          addWithProducers(producer, depth + 1);
        }
      }
    }

    for (final goal in subgoals) {
      for (final action in registries.actionsForSkill(goal.skill)) {
        if (action.unlockLevel < goal.targetLevel) addWithProducers(action, 0);
      }
    }

    final columns = <_Column>[];
    for (final action in actions) {
      final ticks = rates.ticksPerSuccess(action);
      if (ticks == null) continue;
      final xp = <Skill, double>{
        if (rates.targets.containsKey(action.skill))
          action.skill: action.xp / ticks,
      };
      final items = <MelvorId, double>{};
      for (final MapEntry(key: id, value: n) in action.recipe.outputs.entries) {
        items[id] = (items[id] ?? 0) + n / ticks;
      }
      for (final MapEntry(key: id, value: n) in action.recipe.inputs.entries) {
        items[id] = (items[id] ?? 0) - n / ticks;
      }
      columns.add(_Column(action, xp, items));
    }
    return SkillGoalLp._(subgoals, columns);
  }

  SkillGoalLp._(this.subgoals, this._columns)
    : _items = {
        for (final c in _columns)
          for (final e in c.itemsPerTick.entries)
            if (e.value < 0) e.key,
      }.toList();

  /// The program for [goal], or null for goals it doesn't cover (GP goals).
  static SkillGoalLp? forGoal(Registries registries, Goal goal) {
    final subgoals = switch (goal) {
      ReachSkillLevelGoal() => [goal],
      MultiSkillGoal(:final subgoals) => subgoals,
      ReachGpGoal() => null,
    };
    return subgoals == null ? null : SkillGoalLp(registries, subgoals);
  }

  /// Longest producer chain followed from a goal action (ore -> bar ->
  /// dagger is two steps).
  static const _maxChainDepth = 3;

  /// The skill targets this program covers.
  final List<ReachSkillLevelGoal> subgoals;

  final List<_Column> _columns;

  /// Items some column consumes: one balance row each.
  final List<MelvorId> _items;

  /// The actions the program chooses between.
  Iterable<SkillAction> get actions => _columns.map((c) => c.action);

  /// Solves from [state], or returns null when the targets cannot be reached
  /// with these actions (an input nothing makes, or a skill with no rate).
  SkillGoalLpSolution? solve(GlobalState state) {
    final rows = <List<double>>[];
    final demands = <double>[];
    final skills = <Skill>[];
    for (final goal in subgoals) {
      final remaining = goal.remaining(state);
      if (remaining <= 0) continue;
      skills.add(goal.skill);
      rows.add([for (final c in _columns) c.xpPerTick[goal.skill] ?? 0]);
      demands.add(remaining);
    }
    if (skills.isEmpty) {
      return const SkillGoalLpSolution(
        ticks: 0,
        ticksByAction: {},
        ticksPerXp: {},
      );
    }
    for (final item in _items) {
      rows.add([for (final c in _columns) c.itemsPerTick[item] ?? 0]);
      demands.add(-state.inventory.countById(item).toDouble());
    }

    final result = solveCoveringLp(
      costs: List.filled(_columns.length, 1),
      rows: rows,
      demands: demands,
    );
    return switch (result) {
      CoveringLpInfeasible() => null,
      CoveringLpSolution(:final objective, :final allocation) =>
        SkillGoalLpSolution(
          ticks: max(0, objective - 1e-6).ceil(),
          ticksByAction: {
            for (var j = 0; j < _columns.length; j++)
              if (allocation[j] > 0) _columns[j].action: allocation[j],
          },
          ticksPerXp: {
            for (var i = 0; i < skills.length; i++)
              skills[i]: result.shadowPrices[i],
          },
        ),
    };
  }
}
