/// The order of a goal's milestones: questions like "train Agility first?"
/// or "when to train Firemaking?", answered by scoring orders with the
/// projection rather than by searching raw game states.
///
/// The stage LP trains every skill of a goal at once, in the proportions
/// that finish soonest from where it stands. It can't see that reaching a
/// level early pays later: Agility 50 builds Stepping Stones sooner, which
/// speeds Woodcutting for the rest of the goal. A milestone order makes
/// the projection reach the milestones in turn before the goal
/// ([projectGoal]'s `milestones`); [searchMilestones] builds one greedily,
/// keeping the milestone that most shortens the projection at each step,
/// then improves it by swapping and dropping milestones.
///
/// The projection ranks orders only to within its own error (#1085), so
/// [planWithMilestones] can also run the best few on the engine
/// (`rescore`) and keep the one that finishes first there (#1084).
library;

import 'dart:math';

import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/solver/core/goal.dart';
import 'package:logic/src/solver/strategy/controller.dart';
import 'package:logic/src/solver/strategy/investment.dart';
import 'package:logic/src/solver/strategy/investments.dart';
import 'package:logic/src/solver/strategy/projection.dart';
import 'package:logic/src/state.dart';
import 'package:meta/meta.dart';

/// A milestone order the search scored, and its projected ticks (null when
/// the projection couldn't reach the goal that way).
@immutable
class ScoredOrder {
  const ScoredOrder(this.milestones, this.ticks);

  final List<Goal> milestones;
  final double? ticks;

  @override
  String toString() =>
      '${milestones.map((m) => m.describe()).join(' -> ')}: '
      '${ticks?.round() ?? 'unreachable'}';
}

/// What [searchMilestones] found.
@immutable
class MilestoneSearch {
  const MilestoneSearch({
    required this.baselineTicks,
    required this.best,
    required this.scored,
  });

  /// The goal projected with no milestones.
  final double baselineTicks;

  /// The best order found, or empty when none beat the baseline.
  final ScoredOrder best;

  /// Every order scored, in the order the search scored them.
  final List<ScoredOrder> scored;
}

/// The milestones worth trying first for [goal]: each skill to half its
/// target, each skill to its target, and every skill but one to its target
/// (the one left for last).
List<Goal> milestoneOptions(Goal goal) {
  final targets = switch (goal) {
    ReachSkillLevelGoal() => [goal],
    MultiSkillGoal(:final subgoals) => subgoals,
    ReachGpGoal() => const <ReachSkillLevelGoal>[],
  };
  if (targets.length < 2) return const [];
  return [
    for (final t in targets)
      if (t.targetLevel >= 4) ReachSkillLevelGoal(t.skill, t.targetLevel ~/ 2),
    for (final t in targets) t,
    for (final last in targets)
      MultiSkillGoal([
        for (final t in targets)
          if (t != last) t,
      ]),
  ];
}

/// Builds a milestone order for [goal] from [state]: at each step, tries
/// every option ([milestoneOptions] by default) after the order so far and
/// keeps the one that most shortens the projection, as long as it does by
/// more than [minGain] (a fraction of the ticks; smaller gains are within
/// the projection's noise). Stops after [maxMilestones]. Then a local
/// search ([neighborOrders]) swaps neighboring milestones and drops each
/// one, keeping any change that wins by [minGain], until none does: a
/// greedy prefix can't move a milestone it took early. [localSearch]
/// false skips it.
///
/// Orders are scored with a fixed list of [purchases] (the plan's
/// investments without milestones) so the search costs one projection per
/// option; plan the investments again for the order it picks.
MilestoneSearch searchMilestones(
  GlobalState state,
  Goal goal, {
  List<Investment> purchases = const [],
  Set<MelvorId> noBuy = const {},
  List<Goal>? options,
  int maxMilestones = 3,
  double minGain = 0.01,
  bool localSearch = true,
}) {
  double? score(List<Goal> milestones) => projectGoal(
    state,
    goal,
    purchases: purchases,
    milestones: milestones,
    noBuy: noBuy,
  )?.ticks;

  final baseline = score(const []);
  if (baseline == null) {
    return const MilestoneSearch(
      baselineTicks: double.infinity,
      best: ScoredOrder([], null),
      scored: [],
    );
  }
  final scored = <ScoredOrder>[];
  var best = ScoredOrder(const [], baseline);
  final tries = options ?? milestoneOptions(goal);
  for (var step = 0; step < maxMilestones; step++) {
    ScoredOrder? stepBest;
    for (final option in tries) {
      if (isImplied(option, best.milestones)) continue;
      final order = ScoredOrder([
        ...best.milestones,
        option,
      ], score([...best.milestones, option]));
      scored.add(order);
      final ticks = order.ticks;
      if (ticks != null && (stepBest == null || ticks < stepBest.ticks!)) {
        stepBest = order;
      }
    }
    if (stepBest == null || stepBest.ticks! >= best.ticks! * (1 - minGain)) {
      break;
    }
    best = stepBest;
  }
  // Local search: take the first neighbor that wins, until none does.
  final seen = {for (final order in scored) _orderKey(order.milestones)};
  var improved = localSearch;
  while (improved) {
    improved = false;
    for (final milestones in neighborOrders(best.milestones)) {
      if (!seen.add(_orderKey(milestones))) continue;
      final order = ScoredOrder(milestones, score(milestones));
      scored.add(order);
      final ticks = order.ticks;
      if (ticks != null && ticks < best.ticks! * (1 - minGain)) {
        best = order;
        improved = true;
        break;
      }
    }
  }
  return MilestoneSearch(baselineTicks: baseline, best: best, scored: scored);
}

/// The orders one step from [milestones]: each neighboring pair swapped,
/// and each milestone dropped. An order with a milestone an earlier one
/// already reaches ([isImplied]) is left out.
List<List<Goal>> neighborOrders(List<Goal> milestones) {
  bool valid(List<Goal> order) => [
    for (var i = 0; i < order.length; i++) i,
  ].every((i) => !isImplied(order[i], order.sublist(0, i)));
  return [
    for (var i = 0; i + 1 < milestones.length; i++)
      [
        ...milestones.sublist(0, i),
        milestones[i + 1],
        milestones[i],
        ...milestones.sublist(i + 2),
      ],
    for (var i = 0; i < milestones.length; i++)
      [...milestones.sublist(0, i), ...milestones.sublist(i + 1)],
  ].where(valid).toList();
}

String _orderKey(List<Goal> milestones) =>
    milestones.map((m) => m.describe()).join(' -> ');

/// A candidate plan, run on the engine to score it.
@immutable
class RescoredPlan {
  const RescoredPlan(this.label, this.plan, this.run);

  /// Where the plan came from: the joint plan, an order, or an order with
  /// its investments planned again.
  final String label;

  final StrategicPlan plan;
  final StrategicRun run;

  @override
  String toString() =>
      '$label: plan ${plan.projection.ticks.round()} '
      'actual ${run.goalReached ? run.ticks : 'failed (${run.failure})'}';
}

/// The best [k] distinct orders with milestones that [search] scored,
/// soonest projection first.
List<ScoredOrder> topOrders(MilestoneSearch search, int k) {
  final byKey = <String, ScoredOrder>{};
  for (final order in search.scored) {
    if (order.ticks == null || order.milestones.isEmpty) continue;
    byKey.putIfAbsent(_orderKey(order.milestones), () => order);
  }
  final sorted = byKey.values.toList()
    ..sort((a, b) => a.ticks!.compareTo(b.ticks!));
  return sorted.take(k).toList();
}

/// The strategic plan for [goal] with a milestone order: plans the
/// investments jointly ([planInvestments]), searches for an order with
/// them ([searchMilestones]), and if one wins, plans the investments again
/// for it. Re-planning is greedy and can do worse than the joint plan's
/// investments did in the search, so the plan is whichever of the three
/// projects soonest.
///
/// With [rescore] above zero the projection doesn't choose: the joint
/// plan, the [rescore] best orders with the joint investments, and the
/// best order with its investments planned again each run on the engine
/// ([runStrategy], seeded with [seed]), and the plan is the one that
/// reaches the goal first. Each run costs about what planning did.
({
  StrategicPlan plan,
  StrategicPlan joint,
  MilestoneSearch search,
  List<RescoredPlan> rescored,
})?
planWithMilestones(
  GlobalState state,
  Goal goal, {
  int maxMilestones = 3,
  int rescore = 0,
  int seed = 1,
}) {
  final joint = planInvestments(state, goal);
  if (joint == null) return null;
  final purchases = [for (final p in joint.purchases) p.purchase];
  final search = searchMilestones(
    state,
    goal,
    purchases: purchases,
    noBuy: joint.noBuy,
    maxMilestones: maxMilestones,
  );
  StrategicPlan? withJointInvestments(List<Goal> milestones) {
    final projection = projectGoal(
      state,
      goal,
      purchases: purchases,
      milestones: milestones,
      noBuy: joint.noBuy,
    );
    if (projection == null) return null;
    return StrategicPlan(
      goal: goal,
      purchases: joint.purchases,
      rejected: joint.rejected,
      projection: projection,
      baselineTicks: joint.baselineTicks,
      noBuy: joint.noBuy,
      milestones: milestones,
    );
  }

  final milestones = search.best.milestones;
  final replanned = milestones.isEmpty
      ? null
      : planInvestments(state, goal, milestones: milestones);
  if (rescore > 0) {
    final candidates = <(String, StrategicPlan)>[
      ('joint', joint),
      for (final order in topOrders(search, rescore))
        if (withJointInvestments(order.milestones) case final plan?)
          (_orderKey(order.milestones), plan),
      if (replanned != null)
        ('${_orderKey(milestones)} (investments re-planned)', replanned),
    ];
    final rescored = [
      for (final (label, plan) in candidates)
        RescoredPlan(
          label,
          plan,
          runStrategy(state, goal, random: Random(seed), given: plan),
        ),
    ];
    final reached = rescored.where((r) => r.run.goalReached);
    final best = reached.isEmpty
        ? null
        : reached.reduce((a, b) => b.run.ticks < a.run.ticks ? b : a);
    return (
      plan: best?.plan ?? joint,
      joint: joint,
      search: search,
      rescored: rescored,
    );
  }
  var plan = joint;
  if (milestones.isNotEmpty) {
    final fixed = withJointInvestments(milestones);
    if (fixed != null && fixed.projection.ticks < plan.projection.ticks) {
      plan = fixed;
    }
    if (replanned != null &&
        replanned.projection.ticks < plan.projection.ticks) {
      plan = replanned;
    }
  }
  return (
    plan: plan,
    joint: joint,
    search: search,
    rescored: const <RescoredPlan>[],
  );
}

/// Whether reaching [earlier] already reaches [milestone]: the search
/// skips it then.
bool isImplied(Goal milestone, List<Goal> earlier) {
  final levels = <Skill, int>{};
  for (final goal in earlier) {
    for (final t in _targets(goal)) {
      if ((levels[t.skill] ?? 0) < t.targetLevel) {
        levels[t.skill] = t.targetLevel;
      }
    }
  }
  return _targets(
    milestone,
  ).every((t) => (levels[t.skill] ?? 0) >= t.targetLevel);
}

List<ReachSkillLevelGoal> _targets(Goal goal) => switch (goal) {
  ReachSkillLevelGoal() => [goal],
  MultiSkillGoal(:final subgoals) => subgoals,
  ReachGpGoal() => const [],
};
