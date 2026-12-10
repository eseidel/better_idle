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
/// keeping the milestone that most shortens the projection at each step.
library;

import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/solver/core/goal.dart';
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
/// the projection's noise). Stops after [maxMilestones].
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
  return MilestoneSearch(baselineTicks: baseline, best: best, scored: scored);
}

/// The strategic plan for [goal] with a milestone order: plans the
/// investments jointly ([planInvestments]), searches for an order with
/// them ([searchMilestones]), and if one wins, plans the investments again
/// for it. Re-planning is greedy and can do worse than the joint plan's
/// investments did in the search, so the plan is whichever of the three
/// projects soonest.
({StrategicPlan plan, StrategicPlan joint, MilestoneSearch search})?
planWithMilestones(GlobalState state, Goal goal, {int maxMilestones = 3}) {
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
  final milestones = search.best.milestones;
  var plan = joint;
  if (milestones.isNotEmpty) {
    final fixed = projectGoal(
      state,
      goal,
      purchases: purchases,
      milestones: milestones,
      noBuy: joint.noBuy,
    );
    if (fixed != null && fixed.ticks < plan.projection.ticks) {
      plan = StrategicPlan(
        goal: goal,
        purchases: joint.purchases,
        rejected: joint.rejected,
        projection: fixed,
        baselineTicks: joint.baselineTicks,
        noBuy: joint.noBuy,
        milestones: milestones,
      );
    }
    final replanned = planInvestments(state, goal, milestones: milestones);
    if (replanned != null &&
        replanned.projection.ticks < plan.projection.ticks) {
      plan = replanned;
    }
  }
  return (plan: plan, joint: joint, search: search);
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
