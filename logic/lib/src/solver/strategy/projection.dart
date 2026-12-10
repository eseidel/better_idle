/// Projecting a goal forward stage by stage with the stage LP.
///
/// A stage is a span where no unlock or purchase changes any rate
/// (doc/solver/redesign.md, section 3). The projection solves the stage LP
/// from the current state, follows its allocation until the first event
/// that changes rates (a skill reaching a level that unlocks an action, a
/// planned purchase becoming affordable) and solves again. Its total is the
/// strategic layer's `T(s, G)`: the time to the goal from a state, with a
/// given list of purchases bought in order as soon as the GP from selling
/// what the plan makes covers each.
///
/// The projection is analytic: it adds XP and GP at the LP's rates rather
/// than playing the engine, so it costs one LP solve per stage. Mastery is
/// held where it starts, which makes long projections a little pessimistic.
library;

import 'dart:math';

import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/shop.dart';
import 'package:logic/src/data/xp.dart';
import 'package:logic/src/solver/analysis/estimate_rates.dart' show Rates;
import 'package:logic/src/solver/analysis/measured_rates.dart';
import 'package:logic/src/solver/analysis/stage_lp.dart';
import 'package:logic/src/solver/core/goal.dart';
import 'package:logic/src/state.dart';
import 'package:meta/meta.dart';

/// Why a projected stage ended.
sealed class StageEnd {
  const StageEnd();
}

/// The goal was reached.
@immutable
class GoalReached extends StageEnd {
  const GoalReached();

  @override
  String toString() => 'goal reached';
}

/// A skill reached a level that unlocks something.
@immutable
class LevelReached extends StageEnd {
  const LevelReached(this.skill, this.level);

  final Skill skill;
  final int level;

  @override
  String toString() => '${skill.name} $level';
}

/// A planned purchase was bought.
@immutable
class PurchaseMade extends StageEnd {
  const PurchaseMade(this.purchase);

  final ShopPurchase purchase;

  @override
  String toString() => 'bought ${purchase.name}';
}

/// One span of the projection: what the LP spent its time on and why the
/// span ended.
@immutable
class ProjectedStage {
  const ProjectedStage({
    required this.startTick,
    required this.ticks,
    required this.shares,
    required this.end,
  });

  /// Ticks into the projection when the stage starts.
  final double startTick;

  /// The stage's length in ticks.
  final double ticks;

  /// Fraction of the stage's time on each action.
  final Map<SkillAction, double> shares;

  final StageEnd end;
}

/// A goal projected forward from a state.
@immutable
class Projection {
  const Projection({required this.ticks, required this.stages});

  /// Ticks to the goal.
  final double ticks;

  final List<ProjectedStage> stages;

  /// When each purchase the projection made happened, in ticks.
  Map<ShopPurchase, double> get purchaseTicks => {
    for (final stage in stages)
      if (stage.end case PurchaseMade(:final purchase))
        purchase: stage.startTick + stage.ticks,
  };
}

/// The GP cost of [purchase] from [state], or null if it costs anything
/// but GP (the strategic layer only plans GP purchases for now).
int? gpCostOf(GlobalState state, ShopPurchase purchase) {
  if (purchase.cost.items.isNotEmpty) return null;
  final costs = purchase.cost.currencyCosts(
    bankSlotsPurchased: state.shop.bankSlotsPurchased,
    hasMerchantsPermit: state.hasMerchantsPermit,
  );
  if (costs.length != 1 || costs.single.$1 != Currency.gp) return null;
  return costs.single.$2;
}

/// Projects [goal] from [state], buying each of [purchases] as soon as the
/// GP covers it, its level requirements are met and the shop shows it;
/// the cheapest first when several qualify.
///
/// Returns null when some stage can't reach the goal with what is unlocked
/// (the stage LP is infeasible) or the projection stalls.
Projection? projectGoal(
  GlobalState state,
  Goal goal, {
  List<ShopPurchase> purchases = const [],
  int maxStages = 400,
}) {
  final registries = state.registries;
  final oracle = RateOracle.of(registries);
  var s = state;
  var gp = state.gp.toDouble();
  var tick = 0.0;
  final pending = [...purchases];
  final stages = <ProjectedStage>[];

  for (var i = 0; i < maxStages; i++) {
    final xpNeeded = xpNeededFor(s, goal);
    if (xpNeeded.isEmpty) return Projection(ticks: tick, stages: stages);

    // Buy the cheapest planned purchase the state can make, at once, if
    // the GP covers it.
    final next = _cheapestEligible(s, pending);
    if (next != null && gp >= next.cost) {
      final purchase = next.purchase;
      gp -= next.cost;
      s = s.copyWith(shop: s.shop.withPurchase(purchase.id));
      pending.remove(purchase);
      stages.add(
        ProjectedStage(
          startTick: tick,
          ticks: 0,
          shares: const {},
          end: PurchaseMade(purchase),
        ),
      );
      continue;
    }

    final solution = solveStageLp(s, xpNeeded: xpNeeded);
    if (solution == null || solution.ticks <= 0) return null;
    final total = solution.ticks;
    final shares = {
      for (final MapEntry(:key, :value) in solution.ticksByAction.entries)
        key: value / total,
    };
    final rates = {for (final a in shares.keys) a: oracle.ratesFor(s, a)};

    // XP per tick in every skill the allocation trains, and GP per tick
    // from selling what it makes beyond what it uses.
    final xpPerTick = <Skill, double>{};
    final netItems = <MelvorId, double>{};
    var gpPerTick = 0.0;
    for (final MapEntry(key: action, value: share) in shares.entries) {
      final r = rates[action]!;
      for (final MapEntry(:key, :value) in r.xpPerTickBySkill.entries) {
        xpPerTick[key] = (xpPerTick[key] ?? 0) + share * value;
      }
      gpPerTick += share * r.directGpPerTick;
      _addNet(netItems, r, share);
    }
    for (final MapEntry(:key, :value) in netItems.entries) {
      if (value > 0) {
        gpPerTick += value * registries.items.byId(key).sellsFor;
      }
    }

    // The first event: the goal, a level that unlocks something, or the
    // next purchase becoming affordable.
    var dt = total;
    StageEnd end = const GoalReached();
    for (final MapEntry(key: skill, value: rate) in xpPerTick.entries) {
      if (rate <= 0) continue;
      final level = _nextBoundary(s, skill, goal, pending);
      if (level == null) continue;
      final xpLeft = startXpForLevel(level) - s.skillState(skill).xp;
      final t = max(xpLeft, 0) / rate;
      if (t < dt) {
        dt = t;
        end = LevelReached(skill, level);
      }
    }
    if (next != null && gpPerTick > 0) {
      final t = (next.cost - gp) / gpPerTick;
      if (t < dt) {
        dt = t;
        end = PurchaseMade(next.purchase);
      }
    }
    dt = max(dt, 1);

    for (final MapEntry(key: skill, value: rate) in xpPerTick.entries) {
      s = s.addSkillXp(skill, (rate * dt).ceil());
    }
    gp += gpPerTick * dt;
    stages.add(
      ProjectedStage(startTick: tick, ticks: dt, shares: shares, end: end),
    );
    tick += dt;
  }
  return null;
}

void _addNet(Map<MelvorId, double> net, Rates rates, double share) {
  for (final MapEntry(:key, :value) in rates.itemFlowsPerTick.entries) {
    net[key] = (net[key] ?? 0) + share * value;
  }
  for (final MapEntry(:key, :value) in rates.itemsConsumedPerTick.entries) {
    net[key] = (net[key] ?? 0) - share * value;
  }
}

/// The cheapest of [pending] that [state] could buy now given the GP: its
/// level requirements met and the shop showing it (the tier before it
/// owned). Null if none is.
({ShopPurchase purchase, int cost})? _cheapestEligible(
  GlobalState state,
  List<ShopPurchase> pending,
) {
  if (pending.isEmpty) return null;
  final shop = state.registries.shop;
  final visible = shop
      .visiblePurchases(state.shop.purchaseCounts, gameMode: state.gameMode)
      .toSet();
  ({ShopPurchase purchase, int cost})? best;
  for (final purchase in pending) {
    if (!visible.contains(purchase)) continue;
    final levelsMet = shop
        .skillLevelRequirements(purchase)
        .every((r) => state.skillState(r.skill).skillLevel >= r.level);
    final cost = gpCostOf(state, purchase);
    if (!levelsMet || cost == null) continue;
    if (best == null || cost < best.cost) {
      best = (purchase: purchase, cost: cost);
    }
  }
  return best;
}

/// The next level of [skill] above the current one where rates can change:
/// an action unlocks, the goal's target, or a planned purchase's level
/// requirement. Null if none is left.
int? _nextBoundary(
  GlobalState state,
  Skill skill,
  Goal goal,
  List<ShopPurchase> pending,
) {
  final level = state.skillState(skill).skillLevel;
  int? best;
  void consider(int candidate) {
    if (candidate > level && (best == null || candidate < best!)) {
      best = candidate;
    }
  }

  for (final action in state.registries.actionsForSkill(skill)) {
    consider(action.unlockLevel);
  }
  if (goal case ReachSkillLevelGoal(
    skill: final s,
    :final targetLevel,
  ) when s == skill) {
    consider(targetLevel);
  }
  if (goal case MultiSkillGoal(:final subgoals)) {
    for (final g in subgoals) {
      if (g.skill == skill) consider(g.targetLevel);
    }
  }
  for (final purchase in pending) {
    for (final r in state.registries.shop.skillLevelRequirements(purchase)) {
      if (r.skill == skill) consider(r.level);
    }
  }
  return best;
}
