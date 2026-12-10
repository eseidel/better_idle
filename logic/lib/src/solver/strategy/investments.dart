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
/// none pays back. Investments today are the shop's skill upgrades (tools
/// and other interval upgrades) for the skills the goal trains; each tier
/// becomes a candidate once the tier before it is planned.
library;

import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/shop.dart';
import 'package:logic/src/solver/core/goal.dart';
import 'package:logic/src/solver/strategy/projection.dart';
import 'package:logic/src/state.dart';
import 'package:meta/meta.dart';

/// An investment the planner scored, with its payback when it was chosen
/// or rejected.
@immutable
class ScoredInvestment {
  const ScoredInvestment(this.purchase, this.paybackTicks);

  final ShopPurchase purchase;

  /// Ticks the goal finishes sooner with it (negative: it costs more time
  /// than it saves).
  final double paybackTicks;

  @override
  String toString() =>
      '${purchase.name} (${paybackTicks >= 0 ? 'saves' : 'costs'} '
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
}

/// Plans investments for [goal] from [state], or returns null when even
/// the baseline projection can't reach it.
StrategicPlan? planInvestments(
  GlobalState state,
  Goal goal, {
  int maxPurchases = 30,
}) {
  final baseline = projectGoal(state, goal);
  if (baseline == null) return null;
  var best = baseline;
  final chosen = <ScoredInvestment>[];
  var rejected = <ScoredInvestment>[];
  final skills = {
    for (final stage in baseline.stages)
      for (final action in stage.shares.keys) action.skill,
  };

  for (var i = 0; i < maxPurchases; i++) {
    final plan = [for (final c in chosen) c.purchase];
    final scored = <ScoredInvestment>[];
    Projection? bestWith;
    for (final candidate in _candidates(state, skills, plan)) {
      final projection = projectGoal(
        state,
        goal,
        purchases: [...plan, candidate],
      );
      if (projection == null) continue;
      final payback = best.ticks - projection.ticks;
      scored.add(ScoredInvestment(candidate, payback));
      if (payback > 0 &&
          (bestWith == null || projection.ticks < bestWith.ticks)) {
        bestWith = projection;
      }
    }
    scored.sort((a, b) => b.paybackTicks.compareTo(a.paybackTicks));
    if (bestWith == null) {
      rejected = scored;
      break;
    }
    chosen.add(scored.first);
    best = bestWith;
  }
  return StrategicPlan(
    goal: goal,
    purchases: chosen,
    rejected: rejected,
    projection: best,
    baselineTicks: baseline.ticks,
  );
}

/// The skill upgrades visible once [plan] is bought, for [skills]: those
/// the goal trains, its own and those whose actions make its inputs.
Iterable<ShopPurchase> _candidates(
  GlobalState state,
  Set<Skill> skills,
  List<ShopPurchase> plan,
) {
  var shop = state.shop;
  for (final p in plan) {
    shop = shop.withPurchase(p.id);
  }
  return [
    for (final (purchase, _) in state.registries.shop.availableSkillUpgrades(
      shop.purchaseCounts,
      gameMode: state.gameMode,
    ))
      // An upgrade may speed several skills (Master of Nature); any one the
      // goal trains makes it a candidate.
      if (purchase.contains.modifiers.skillIntervalSkillIds.any(
            (id) => skills.any((s) => s.id == id),
          ) &&
          !plan.contains(purchase) &&
          gpCostOf(state, purchase) != null)
        purchase,
  ];
}
