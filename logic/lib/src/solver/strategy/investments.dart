/// The strategic layer: which permanent investments to make toward a goal,
/// and in what order (doc/solver/redesign.md, section 5).
///
/// An investment is worth making when the goal projected with it, bought as
/// soon as selling the plan's output pays for it, finishes sooner than
/// without it:
///
///     payback(I) = T(s, G, plan) - T(s, G, plan + I)
///
/// [projectGoal] is `T`. It charges an investment its real cost: GP comes
/// from selling what training makes, so an expensive tool arrives late and
/// saves time only on what is left of the goal. The planner is greedy: it
/// adds the investment with the best payback, re-scores, and stops when
/// none pays back. Investments ([Investment]) are the shop's skill upgrades
/// (tools and other interval upgrades) for the skills the goal trains, each
/// tier a candidate once the tier before it is planned, and agility
/// obstacles whose modifiers touch those skills, each with fillers for the
/// course slots before it (#889).
///
/// Before investing, the planner decides which inputs to buy rather than
/// make. Each stage LP sees only its own stage, so it buys whatever is
/// cheapest now: Bread from bought flour beats Shrimp from Cooking 1,
/// but never trains Fishing, and shrimp-then-better-fish wins the whole
/// goal. [shopInputsToSkip] projects the goal without each input it buys
/// and keeps the cheaper.
library;

import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/solver/analysis/feasibility.dart' show Reachability;
import 'package:logic/src/solver/analysis/planned_action.dart';
import 'package:logic/src/solver/analysis/stage_lp.dart' show xpNeededFor;
import 'package:logic/src/solver/core/goal.dart';
import 'package:logic/src/solver/strategy/investment.dart';
import 'package:logic/src/solver/strategy/projection.dart';
import 'package:logic/src/solver/strategy/unlocks.dart';
import 'package:logic/src/state.dart';
import 'package:meta/meta.dart';

/// An investment the planner scored, with its payback when it was chosen
/// or rejected.
@immutable
class ScoredInvestment {
  const ScoredInvestment(this.purchase, this.paybackTicks);

  final Investment purchase;

  /// Ticks the goal finishes sooner with it (negative: it costs more time
  /// than it saves).
  final double paybackTicks;

  /// Whether the goal can't train without it ([enablingInvestments]).
  bool get isRequired => paybackTicks == double.infinity;

  @override
  String toString() => isRequired
      ? '${purchase.name} (required)'
      : '${purchase.name} (${paybackTicks >= 0 ? 'saves' : 'costs'} '
            '${paybackTicks.abs().round()} ticks)';
}

/// The strategic plan for a goal: purchases chosen, and the projection
/// that follows them.
@immutable
class StrategicPlan {
  const StrategicPlan({
    required this.goal,
    required this.purchases,
    required this.rejected,
    required this.projection,
    required this.baselineTicks,
    this.noBuy = const {},
    this.milestones = const [],
  });

  final Goal goal;

  /// The purchases to make, in order, with the payback each had when the
  /// planner chose it.
  final List<ScoredInvestment> purchases;

  /// Candidates still on the table when the planner stopped, none of which
  /// paid back.
  final List<ScoredInvestment> rejected;

  /// The goal projected with [purchases].
  final Projection projection;

  /// The goal projected with no purchases.
  final double baselineTicks;

  /// Inputs the plan makes rather than buys from the shop.
  final Set<MelvorId> noBuy;

  /// Milestones the plan reaches, in order, before the goal.
  final List<Goal> milestones;
}

/// The inputs to make rather than buy for [goal] from [state]: projects
/// the goal buying whatever the stage LPs choose, then without each bought
/// input, most GP first, keeping each change that finishes sooner.
///
/// Returns the inputs to skip and the projection with them skipped, or
/// null when no projection reaches the goal.
({Set<MelvorId> noBuy, Projection projection})? shopInputsToSkip(
  GlobalState state,
  Goal goal, {
  List<Investment> purchases = const [],
  List<Goal> milestones = const [],
}) {
  var best = projectGoal(
    state,
    goal,
    purchases: purchases,
    milestones: milestones,
  );
  if (best == null) return null;
  final noBuy = <MelvorId>{};
  final tried = <MelvorId>{};
  while (true) {
    final bought = best!.boughtInputs.entries
        .where((e) => !tried.contains(e.key))
        .toList();
    if (bought.isEmpty) break;
    bought.sort((a, b) => b.value.compareTo(a.value));
    final item = bought.first.key;
    tried.add(item);
    final without = projectGoal(
      state,
      goal,
      purchases: purchases,
      milestones: milestones,
      noBuy: {...noBuy, item},
    );
    if (without != null && without.ticks < best.ticks) {
      noBuy.add(item);
      best = without;
    }
  }
  return (noBuy: noBuy, projection: best);
}

/// Plans investments for [goal] from [state], reaching [milestones] in
/// order first, or returns null when even the baseline projection can't
/// reach it.
StrategicPlan? planInvestments(
  GlobalState state,
  Goal goal, {
  List<Goal> milestones = const [],
  int maxPurchases = 30,
}) {
  final required = enablingInvestments(state, goal);
  final inputs = shopInputsToSkip(
    state,
    goal,
    purchases: required,
    milestones: milestones,
  );
  if (inputs == null) return null;
  final noBuy = inputs.noBuy;
  final baseline = inputs.projection;
  var best = baseline;
  final chosen = <ScoredInvestment>[
    for (final r in required) ScoredInvestment(r, double.infinity),
  ];
  var rejected = <ScoredInvestment>[];
  final skills = {
    for (final stage in baseline.stages) ...{
      for (final action in stage.shares.keys) action.skill,
      if (stage.plotShares.isNotEmpty) Skill.farming,
    },
  };

  // Each candidate's payback when last scored. Paybacks mostly shrink as
  // the plan grows (an axe saves less once a better one is planned), so a
  // candidate's last payback bounds its next: each round scores candidates
  // best bound first and stops once no bound left can beat the best found
  // (lazy greedy, #1003). A candidate never scored has no bound and is
  // always scored; one that last saved nothing isn't scored again.
  final bounds = <Investment, double>{};
  for (var i = 0; i < maxPurchases; i++) {
    final plan = [for (final c in chosen) c.purchase];
    double bound(Investment c) => bounds[c] ?? double.infinity;
    final candidates = _candidates(state, best.end, skills, plan).toList()
      ..sort((a, b) => bound(b).compareTo(bound(a)));
    final scored = <Investment, double>{};
    final projections = <Investment, Projection>{};
    ScoredInvestment? pick;
    var next = 0;
    while (true) {
      // The best scored this round that pays back.
      Investment? top;
      for (final MapEntry(key: c, value: payback) in scored.entries) {
        if (payback > 0 && (top == null || payback > scored[top]!)) top = c;
      }
      final floor = top == null ? 0.0 : scored[top]!;
      if (next < candidates.length && bound(candidates[next]) > floor) {
        final candidate = candidates[next++];
        final projection = projectGoal(
          state,
          goal,
          purchases: [...plan, candidate],
          milestones: milestones,
          noBuy: noBuy,
        );
        // One the goal is reached before affording saves nothing, though
        // its level requirements split stages and move the total a little.
        final payback =
            projection != null &&
                projection.purchaseTicks.containsKey(candidate)
            ? best.ticks - projection.ticks
            : 0.0;
        scored[candidate] = bounds[candidate] = payback;
        if (projection != null) projections[candidate] = projection;
        continue;
      }
      if (top == null) break;
      // It must beat its placebo too: one whose payback is only the stage
      // it splits is no investment.
      final control = projectGoal(
        state,
        goal,
        purchases: [...plan, PlaceboInvestment(top)],
        milestones: milestones,
        noBuy: noBuy,
      );
      if (control == null || control.ticks > projections[top]!.ticks) {
        pick = ScoredInvestment(top, scored[top]!);
        break;
      }
      scored[top] = bounds[top] = 0;
    }
    if (pick == null) {
      rejected = [
        for (final c in candidates) ScoredInvestment(c, scored[c] ?? bound(c)),
      ]..sort((a, b) => b.paybackTicks.compareTo(a.paybackTicks));
      break;
    }
    chosen.add(pick);
    bounds.remove(pick.purchase);
    best = projections[pick.purchase]!;
  }
  return StrategicPlan(
    goal: goal,
    purchases: chosen,
    rejected: rejected,
    projection: best,
    baselineTicks: baseline.ticks,
    noBuy: noBuy,
    milestones: milestones,
  );
}

/// Why the strategic layer can't plan [goal] from [state], naming the
/// first goal skill it can't train and what stops it; null if no skill is
/// blocked that way (the plan may still fail for another reason).
String? whyCannotPlan(GlobalState state, Goal goal) {
  for (final skill in xpNeededFor(state, goal).keys) {
    final what = '${skill.name} ${_targetLevel(goal, skill)}';
    if (skill == Skill.agility) {
      if (const PlannedCourse().isUnlocked(state) ||
          enablingInvestments(state, goal).isNotEmpty) {
        continue;
      }
      return '$what needs an Agility obstacle built, and none can be';
    }
    if (canStart(state, skill) || unlocksFor(state, skill) != null) continue;
    if (plannedActionsFor(state, skill).isEmpty && skill != Skill.farming) {
      return '$what: the strategic layer has no actions that train '
          '${skill.name}';
    }
    final reachable = Reachability(state, atCurrentLevels: true);
    return "$what can't start: ${reachable.whyCannotTrain(skill)}";
  }
  return null;
}

int _targetLevel(Goal goal, Skill skill) => switch (goal) {
  ReachSkillLevelGoal(:final targetLevel) => targetLevel,
  MultiSkillGoal(:final subgoals) =>
    subgoals.firstWhere((g) => g.skill == skill).targetLevel,
  ReachGpGoal() => 0,
};

/// The investments [goal] can't train without from [state]: Agility trains
/// only by running the course, so before anything is built the cheapest
/// obstacle for its first slot (#1002).
List<Investment> enablingInvestments(GlobalState state, Goal goal) {
  final needsAgility = (xpNeededFor(state, goal)[Skill.agility] ?? 0) > 0;
  if (!needsAgility || const PlannedCourse().isUnlocked(state)) {
    return const [];
  }
  final firsts = courseInvestments(state, const {Skill.agility}).where(
    (c) => c.firstSlot == 0 && c.obstacles.length == 1 && c.isEligible(state),
  );
  if (firsts.isEmpty) return const [];
  return [
    firsts.reduce(
      (a, b) => courseValue(state, b) < courseValue(state, a) ? b : a,
    ),
  ];
}

/// The investments open once [plan] is made, for [skills]: those the goal
/// trains, its own and those whose actions make its inputs. Skill upgrades
/// the shop shows next, and course investments from the next empty slot.
/// One that needs a level the plan so far never reaches ([reached], where
/// its projection ends) is left out.
Iterable<Investment> _candidates(
  GlobalState state,
  GlobalState reached,
  Set<Skill> skills,
  List<Investment> plan,
) {
  final planned = plan.fold(state, (s, investment) => investment.apply(s));
  bool reachable(Investment investment) => investment
      .levelRequirements(state)
      .every((r) => reached.skillState(r.skill).skillLevel >= r.level);
  return [
    for (final (purchase, _) in state.registries.shop.availableSkillUpgrades(
      planned.shop.purchaseCounts,
      gameMode: state.gameMode,
    ))
      ShopInvestment(purchase),
    ...courseInvestments(planned, skills),
    ...pillarInvestments(planned, skills),
    ...astrologyInvestments(planned, reached, skills),
    if (skills.contains(Skill.farming)) ...plotInvestments(planned),
  ].where(
    (candidate) =>
        // An upgrade may speed several skills (Master of Nature); any one
        // the goal trains makes it a candidate.
        skills.any(candidate.touches) &&
        !plan.contains(candidate) &&
        candidate.gpCost(state) != null &&
        reachable(candidate),
  );
}
