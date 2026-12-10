/// Projecting a goal forward stage by stage with the stage LP.
///
/// A stage is a span where no unlock or purchase changes any rate
/// (doc/solver/redesign.md, section 3). The projection solves the stage LP
/// from the current state, follows its allocation until the first event
/// that changes rates (a skill reaching a level that unlocks an action, a
/// planned purchase becoming affordable) and solves again. Its total is the
/// strategic layer's `T(s, G)`: the time to the goal from a state, with a
/// given list of investments made in order as soon as the GP from selling
/// what the plan makes covers each. An investment that costs items (an
/// agility obstacle) gets a stage of its own that makes them first.
///
/// The projection is analytic: it adds XP, mastery and GP at the LP's rates
/// rather than playing the engine, so it costs one LP solve per stage.
/// Mastery moves rates only from one stage to the next, which makes long
/// stages a little pessimistic.
library;

import 'dart:math';

import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/xp.dart';
import 'package:logic/src/solver/analysis/estimate_rates.dart' show Rates;
import 'package:logic/src/solver/analysis/farming_rates.dart' show CropRates;
import 'package:logic/src/solver/analysis/fight_rates.dart' show fightSkills;
import 'package:logic/src/solver/analysis/planned_action.dart';
import 'package:logic/src/solver/analysis/stage_lp.dart';
import 'package:logic/src/solver/core/goal.dart';
import 'package:logic/src/solver/strategy/investment.dart';
import 'package:logic/src/solver/strategy/unlocks.dart';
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

/// A planned investment was made.
@immutable
class PurchaseMade extends StageEnd {
  const PurchaseMade(this.purchase);

  final Investment purchase;

  @override
  String toString() => 'bought ${purchase.name}';
}

/// A milestone the plan reaches before training on toward the goal.
@immutable
class MilestoneReached extends StageEnd {
  const MilestoneReached(this.milestone);

  final Goal milestone;

  @override
  String toString() => 'reached ${milestone.describe()}';
}

/// The items a planned investment costs were made.
@immutable
class ItemsMade extends StageEnd {
  const ItemsMade(this.purchase);

  final Investment purchase;

  @override
  String toString() => 'made the items for ${purchase.name}';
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
    this.plotShares = const {},
  });

  /// Ticks into the projection when the stage starts.
  final double startTick;

  /// The stage's length in ticks.
  final double ticks;

  /// Fraction of the stage's time on each action.
  final Map<PlannedAction, double> shares;

  /// Plots growing each crop on average over the stage.
  final Map<CropRates, double> plotShares;

  final StageEnd end;
}

/// A goal projected forward from a state.
@immutable
class Projection {
  const Projection({
    required this.ticks,
    required this.stages,
    required this.end,
    this.boughtInputs = const {},
  });

  /// Ticks to the goal.
  final double ticks;

  /// The state the projection reaches the goal in: levels, mastery and
  /// purchases as projected (its GP is the last stage's start).
  final GlobalState end;

  final List<ProjectedStage> stages;

  /// The inputs the projection bought from the shop, and the GP each
  /// cost in all.
  final Map<MelvorId, double> boughtInputs;

  /// When each investment the projection made happened, in ticks.
  Map<Investment, double> get purchaseTicks => {
    for (final stage in stages)
      if (stage.end case PurchaseMade(:final purchase))
        purchase: stage.startTick + stage.ticks,
  };
}

/// Projects [goal] from [state], making each of [purchases] as soon as the
/// GP covers it and it is eligible (its levels met, the shop showing it,
/// the course slots before it built); the cheapest first when several
/// qualify. Its items, if any, are made in a stage of their own just
/// before.
///
/// [milestones] are reached in order before the goal: each stage trains
/// toward the first one not yet reached ([activeGoal]), so the projection
/// can follow an order the stage LP wouldn't choose on its own.
///
/// Returns null when some stage can't reach the goal with what is unlocked
/// (the stage LP is infeasible) or the projection stalls.
Projection? projectGoal(
  GlobalState state,
  Goal goal, {
  List<Investment> purchases = const [],
  List<Goal> milestones = const [],
  Set<MelvorId> noBuy = const {},
  int maxStages = 400,
}) {
  var s = state;
  var gp = state.gp.toDouble();
  var tick = 0.0;
  final pending = [...purchases];
  final stages = <ProjectedStage>[];
  final boughtInputs = <MelvorId, double>{};
  // The investment whose items the projection has made (it holds no bank).
  Investment? itemsMadeFor;

  for (var i = 0; i < maxStages; i++) {
    final active = activeGoal(s, goal, milestones);
    final xpNeeded = xpNeededFor(s, active);
    if (xpNeeded.isEmpty) {
      return Projection(
        ticks: tick,
        end: s,
        stages: stages,
        boughtInputs: boughtInputs,
      );
    }

    // Buy the cheapest planned purchase the state can make, at once, if
    // the GP covers it.
    var next = cheapestEligible(s, pending);
    if (next != null && gp >= next.cost) {
      final purchase = next.purchase;
      final items = purchase.itemCost(s);
      var ready = items.isEmpty || itemsMadeFor == purchase;
      if (!ready) {
        // Make the items first: a stage that only makes them, earning
        // whatever XP and GP that takes on the way.
        s = s.addCurrency(Currency.gp, gp.floor() - s.gp);
        final making = solveStageLp(s, itemsNeeded: items, noBuy: noBuy);
        if (making == null) {
          // Nothing unlocked makes them yet (Oak Logs before Woodcutting
          // 10): train on and try again at the next stage.
          next = null;
        } else {
          final flows = StageFlows(s, making);
          final dt = making.ticks;
          s = flows.advance(s, dt);
          // The flows sell everything made beyond what is used; the items
          // made for the investment are kept.
          gp += flows.gpPerTick * dt - _saleValue(s, items);
          stages.add(
            ProjectedStage(
              startTick: tick,
              ticks: dt,
              shares: flows.shares,
              plotShares: flows.plotShares,
              end: ItemsMade(purchase),
            ),
          );
          tick += dt;
          itemsMadeFor = purchase;
          ready = gp >= next.cost;
          if (!ready) continue;
        }
      }
      if (ready) {
        gp -= next!.cost;
        s = purchase.apply(s);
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
    }

    // The LP buys inputs with the GP the projection has made so far.
    s = s.addCurrency(Currency.gp, gp.floor() - s.gp);
    var solution = solveStageLp(s, xpNeeded: xpNeeded, noBuy: noBuy);
    if (solution == null) {
      // A goal skill can't start yet: train what unlocks its inputs.
      final unblocked = unblockedXpNeeded(s, active);
      if (unblocked != null) {
        solution = solveStageLp(s, xpNeeded: unblocked, noBuy: noBuy);
      }
    }
    if (solution == null && next != null) {
      // The goal can't train until an investment is made (Agility before
      // its first obstacle): earn what it costs.
      solution = solveStageLp(s, gpNeeded: next.cost, noBuy: noBuy);
    }
    if (solution == null || solution.ticks <= 0) return null;
    final total = solution.ticks;
    final flows = StageFlows(s, solution);
    final shares = flows.shares;
    final gpPerTick = flows.gpPerTick;

    // The first event: the goal (or milestone), a level that unlocks
    // something, or the next purchase becoming affordable.
    var dt = total;
    var end = identical(active, goal)
        ? const GoalReached()
        : MilestoneReached(active);
    if (flows.untilLevel(active, pending) case (
      :final skill,
      :final level,
      :final ticks,
    ) when ticks < dt) {
      dt = ticks;
      end = LevelReached(skill, level);
    }
    if (next != null && gpPerTick > 0) {
      final t = (next.cost - gp) / gpPerTick;
      if (t < dt) {
        dt = t;
        end = PurchaseMade(next.purchase);
      }
    }
    dt = max(dt, 1);

    s = flows.advance(s, dt);
    gp += gpPerTick * dt;
    for (final MapEntry(key: purchase, value: count)
        in solution.bought.entries) {
      final item = purchase.contains.items.single.itemId;
      final cost = ShopInvestment(purchase).gpCost(s) ?? 0;
      boughtInputs[item] =
          (boughtInputs[item] ?? 0) + count * dt / total * cost;
    }
    stages.add(
      ProjectedStage(
        startTick: tick,
        ticks: dt,
        shares: shares,
        plotShares: flows.plotShares,
        end: end,
      ),
    );
    tick += dt;
  }
  return null;
}

/// The flows of a stage LP's allocation from one state: the fraction of
/// time on each action, XP per tick in every skill it trains, and GP per
/// tick from selling what it makes beyond what it uses.
class StageFlows {
  StageFlows(this.state, StageLpSolution solution) {
    final net = <MelvorId, double>{};
    for (final MapEntry(key: action, value: t)
        in solution.ticksByAction.entries) {
      final share = t / solution.ticks;
      shares[action] = share;
      final r = action.rates(state);
      if (action.masteryAction(state) case final id?) {
        masteryPerTick[id] = share * r.masteryXpPerTick;
      }
      for (final MapEntry(:key, :value) in r.xpPerTickBySkill.entries) {
        xpPerTick[key] = (xpPerTick[key] ?? 0) + share * value;
      }
      gpPerTick += share * r.directGpPerTick;
      _addNet(net, r, share);
    }
    // Crops growing beside the actions: their XP, mastery and items.
    for (final MapEntry(key: crop, value: plotTicks)
        in solution.plotTicks.entries) {
      final plots = plotTicks / solution.ticks;
      plotShares[crop] = plots;
      xpPerTick[Skill.farming] =
          (xpPerTick[Skill.farming] ?? 0) + plots * crop.xpPerPlotTick;
      masteryPerTick[crop.crop.id] =
          (masteryPerTick[crop.crop.id] ?? 0) +
          plots * crop.masteryXpPerPlotTick;
      for (final MapEntry(:key, :value) in crop.madePerPlotTick.entries) {
        net[key] = (net[key] ?? 0) + plots * value;
      }
      for (final MapEntry(:key, :value) in crop.usedPerPlotTick.entries) {
        net[key] = (net[key] ?? 0) - plots * value;
      }
    }
    // Inputs bought from the shop: the GP they cost, and the items they add.
    for (final MapEntry(key: purchase, value: count)
        in solution.bought.entries) {
      final perTick = count / solution.ticks;
      for (final (currency, amount) in purchase.cost.currencyCosts(
        bankSlotsPurchased: state.shop.bankSlotsPurchased,
        hasMerchantsPermit: state.hasMerchantsPermit,
      )) {
        if (currency == Currency.gp) gpPerTick -= perTick * amount;
      }
      final gets = purchase.contains.items.single;
      net[gets.itemId] = (net[gets.itemId] ?? 0) + perTick * gets.quantity;
    }
    for (final MapEntry(:key, :value) in net.entries) {
      if (value > 0) {
        gpPerTick += value * state.registries.items.byId(key).sellsFor;
      }
    }
  }

  final GlobalState state;
  final Map<PlannedAction, double> shares = {};

  /// Plots growing each crop on average.
  final Map<CropRates, double> plotShares = {};

  /// [from] after [ticks] at these flows: XP and mastery added. Mastery
  /// moves rates (thieving stealth most of all), so the next stage measures
  /// at the mastery this one reached. The mastery pool is left as it was:
  /// filling it made the plans optimistic (#888).
  GlobalState advance(GlobalState from, double ticks) {
    var s = from;
    for (final MapEntry(key: skill, value: rate) in xpPerTick.entries) {
      s = s.addSkillXp(skill, rate * ticks);
    }
    for (final MapEntry(key: action, value: rate) in masteryPerTick.entries) {
      s = s.addActionMasteryXp(action, rate * ticks);
    }
    return s;
  }

  final Map<Skill, double> xpPerTick = {};

  /// Mastery XP per tick on each action (and crop), at its share of the
  /// time.
  final Map<ActionId, double> masteryPerTick = {};
  double gpPerTick = 0;

  /// The first trained skill to reach a level where rates change, and the
  /// ticks until it does at these flows; null if none will.
  ({Skill skill, int level, double ticks})? untilLevel(
    Goal goal,
    List<Investment> pending,
  ) {
    ({Skill skill, int level, double ticks})? first;
    for (final MapEntry(key: skill, value: rate) in xpPerTick.entries) {
      if (rate <= 0) continue;
      final level = nextRateBoundary(state, skill, goal, pending);
      if (level == null) continue;
      final xpLeft = startXpForLevel(level) - state.skillState(skill).xp;
      final ticks = max(xpLeft, 0) / rate;
      if (first == null || ticks < first.ticks) {
        first = (skill: skill, level: level, ticks: ticks);
      }
    }
    return first;
  }
}

void _addNet(Map<MelvorId, double> net, Rates rates, double share) {
  for (final MapEntry(:key, :value) in rates.itemFlowsPerTick.entries) {
    net[key] = (net[key] ?? 0) + share * value;
  }
  for (final MapEntry(:key, :value) in rates.itemsConsumedPerTick.entries) {
    net[key] = (net[key] ?? 0) - share * value;
  }
}

/// The goal to train toward from [state]: the first of [milestones] not
/// yet reached, or [goal] once they all are.
Goal activeGoal(GlobalState state, Goal goal, List<Goal> milestones) {
  for (final milestone in milestones) {
    if (!milestone.isSatisfied(state)) return milestone;
  }
  return goal;
}

/// The cheapest of [pending] that [state] could make now given the GP and
/// items ([Investment.isEligible]), with its GP cost. Null if none is.
///
/// Cheapest counts what its items sell for as well as its GP: 160
/// stardust for a constellation level costs no GP, but studying for it
/// shouldn't put off a 50 GP axe.
({Investment purchase, int cost})? cheapestEligible(
  GlobalState state,
  List<Investment> pending,
) {
  ({Investment purchase, int cost})? best;
  var bestValue = 0;
  for (final purchase in pending) {
    final cost = purchase.gpCost(state);
    if (cost == null || !purchase.isEligible(state)) continue;
    final value = cost + _saleValue(state, purchase.itemCost(state)).round();
    if (best == null || value < bestValue) {
      best = (purchase: purchase, cost: cost);
      bestValue = value;
    }
  }
  return best;
}

/// What [items] sell for from [state].
double _saleValue(GlobalState state, Map<MelvorId, int> items) =>
    items.entries.fold(
      0,
      (total, e) =>
          total + e.value * state.registries.items.byId(e.key).sellsFor,
    );

/// The next level of [skill] above the current one where rates can change:
/// an action unlocks, the goal's target, or a planned investment's level
/// requirement. Null if none is left.
int? nextRateBoundary(
  GlobalState state,
  Skill skill,
  Goal goal,
  List<Investment> pending,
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
  if (skill == Skill.farming) {
    for (final crop in state.registries.farming.crops) {
      consider(crop.unlockLevel);
    }
  }
  // Every level of a fight skill moves a fight's accuracy and damage, and
  // the player's combat level opens stronger monsters (#1047).
  if (fightSkills.contains(skill)) consider(level + 1);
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
    for (final r in purchase.levelRequirements(state)) {
      if (r.skill == skill) consider(r.level);
    }
  }
  return best;
}
