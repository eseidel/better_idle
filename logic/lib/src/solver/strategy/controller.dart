/// The controller: runs a strategic plan on the engine
/// (doc/solver/redesign.md, section 4).
///
/// The policy comes from the stage LP. Each round solves the LP from the
/// current state and plays its actions in turn on the engine, each for its
/// time share of a round (producers before the actions that use their
/// output). A round ends early at an event that changes rates: a trained
/// skill reaching an unlock level, or the next planned purchase becoming
/// affordable once the surplus is sold. Then the controller sells, buys and
/// solves again. Inventory pressure and deaths are handled by the policy (sell
/// the surplus, restart the action), not by replanning.
library;

import 'dart:math';

import 'package:logic/src/consume_ticks.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/shop.dart';
import 'package:logic/src/solver/analysis/stage_lp.dart';
import 'package:logic/src/solver/core/goal.dart';
import 'package:logic/src/solver/strategy/investments.dart';
import 'package:logic/src/solver/strategy/projection.dart';
import 'package:logic/src/state.dart';
import 'package:logic/src/state_update_builder.dart';
import 'package:logic/src/types/inventory.dart';
import 'package:meta/meta.dart';

/// What running a strategic plan did.
@immutable
class StrategicRun {
  const StrategicRun({
    required this.plan,
    required this.state,
    required this.ticks,
    required this.solves,
    required this.purchased,
    this.failure,
  });

  /// The plan that was run, or null if planning failed.
  final StrategicPlan? plan;

  /// The state the run ended in.
  final GlobalState state;

  /// Game ticks the run took.
  final int ticks;

  /// Stage LP solves (one per round).
  final int solves;

  /// The purchases made, in order.
  final List<ShopPurchase> purchased;

  /// Why the run stopped short of the goal, if it did.
  final String? failure;

  bool get goalReached => failure == null;
}

/// Plans [goal] from [state] with [planInvestments] and runs the plan on
/// the engine until the goal is reached or [maxTicks] pass.
///
/// [roundTicks] caps a round: multi-skill goals alternate their actions
/// within each round, so a shorter round tracks the LP's shares closer at
/// the cost of more solves. A round near a level boundary is still at
/// least [minRoundTicks], so the actions make progress.
StrategicRun runStrategy(
  GlobalState state,
  Goal goal, {
  required Random random,
  int maxTicks = 200000000,
  int roundTicks = 36000,
  int minRoundTicks = 600,
}) {
  final plan = planInvestments(state, goal);
  if (plan == null) {
    return StrategicRun(
      plan: null,
      state: state,
      ticks: 0,
      solves: 0,
      purchased: const [],
      failure: 'the stage LP cannot reach the goal from here',
    );
  }
  final pending = [for (final p in plan.purchases) p.purchase];
  final purchased = <ShopPurchase>[];
  var s = state;
  var ticks = 0;
  var solves = 0;
  var idleRounds = 0;
  // Actions the engine wouldn't run at full health (a thieving target that
  // can hit harder than the player's HP); the LP solves without them.
  final refused = <SkillAction>{};

  StrategicRun finish([String? failure]) => StrategicRun(
    plan: plan,
    state: s,
    ticks: ticks,
    solves: solves,
    purchased: purchased,
    failure: failure,
  );

  while (!goal.isSatisfied(s)) {
    if (ticks >= maxTicks) return finish('ran out of ticks ($maxTicks)');

    // The LP is fractional: it may plan to finish on a partial batch the
    // bank can't start (2 bars where a platebody takes 5). After a round
    // with no progress, solve as if the bank were empty so producers get
    // time again.
    final lpState = idleRounds == 0
        ? s
        : s.copyWith(inventory: Inventory.empty(s.registries.items));
    final solution = solveStageLp(
      lpState,
      xpNeeded: xpNeededFor(s, goal),
      exclude: refused,
    );
    solves++;
    if (solution == null || solution.ticksByAction.isEmpty) {
      return finish('the stage LP cannot reach the goal from here');
    }
    final keep = {
      for (final a in solution.ticksByAction.keys) ...s.effectiveInputs(a).keys,
    };
    s = _buyAffordable(s, pending, purchased, keep);

    // A round ends where the projection's stage would: at the first level
    // that changes rates. Making a later stage's inputs now would bank the
    // wrong ones (Normal Logs where Oak will be burnt).
    final untilLevel = StageFlows(s, solution).untilLevel(goal, pending);
    final round = [
      solution.ticks,
      roundTicks.toDouble(),
      if (untilLevel != null) max(untilLevel.ticks, minRoundTicks),
    ].reduce(min);
    final boundaries = _boundaries(s, goal, solution, pending);
    final next = cheapestEligible(s, pending);
    bool stop(GlobalState now) =>
        boundaries.entries.any(
          (b) => now.skillState(b.key).skillLevel >= b.value,
        ) ||
        (next != null && now.gp + _surplusValue(now, keep) >= next.cost);

    var progressed = false;
    for (final MapEntry(key: action, value: share) in _producersFirst(
      solution.ticksByAction,
    )) {
      // At least two completions: switching actions loses the one in
      // progress, so slivers of time would make no progress at all.
      final budget = max(
        2 * s.meanDurationWithModifiers(action),
        (share / solution.ticks * round).round(),
      );
      final ran = _run(s, action, budget, stop, random);
      if (ran == null) continue;
      if (action is ThievingAction &&
          ran.ticks == 0 &&
          !stop(s) &&
          ran.state.playerHp >= ran.state.maxPlayerHp) {
        refused.add(action);
        continue;
      }
      s = ran.state;
      ticks += ran.ticks;
      if (ran.ticks > 0) progressed = true;
      if (s.inventoryUsed >= s.inventoryCapacity - 1) s = _sell(s, keep);
      if (stop(s)) break;
    }
    idleRounds = progressed ? 0 : idleRounds + 1;
    if (idleRounds >= 3) {
      return finish('no action could run');
    }
  }
  return finish();
}

/// Plays [action] from [state] for up to [ticks], stopping early when
/// [stop] holds or the action stops (inputs used up, a death, a full
/// bank). Null if the action can't start.
({GlobalState state, int ticks})? _run(
  GlobalState state,
  SkillAction action,
  int ticks,
  StopCondition stop,
  Random random,
) {
  GlobalState started;
  try {
    started = state.currentActionId == action.id
        ? state
        : (state.activeActivity == null ? state : state.clearAction())
              .startAction(action, random: random);
  } on Object {
    return null;
  }
  final builder = StateUpdateBuilder(started);
  consumeTicksUntil(
    builder,
    random: random,
    stopCondition: stop,
    maxTicks: ticks,
  );
  final after = builder.build();
  if (builder.ticksElapsed > 0 || after.playerHp >= after.maxPlayerHp) {
    return (state: after, ticks: builder.ticksElapsed);
  }
  // The action refused to run at this HP (thieving a target that could
  // kill): rest until health is back, then the next round retries.
  final resting = StateUpdateBuilder(
    after.activeActivity == null ? after : after.clearAction(),
  );
  consumeTicksUntil(
    resting,
    random: random,
    stopCondition: (s) => s.playerHp >= s.maxPlayerHp,
    maxTicks: ticks,
  );
  return (state: resting.build(), ticks: resting.ticksElapsed);
}

/// [shares] in production order: an action after every action in [shares]
/// that makes its inputs (ore before bars before daggers), so a round makes
/// what its consumers need before they run.
Iterable<MapEntry<SkillAction, double>> _producersFirst(
  Map<SkillAction, double> shares,
) {
  final depth = <SkillAction, int>{};
  int depthOf(SkillAction action, Set<SkillAction> visiting) {
    final known = depth[action];
    if (known != null) return known;
    if (!visiting.add(action)) return 0; // A cycle; break it anywhere.
    var d = 0;
    for (final input in action.recipe.inputs.keys) {
      for (final producer in shares.keys) {
        if (producer != action && producer.recipe.outputs.containsKey(input)) {
          d = max(d, depthOf(producer, visiting) + 1);
        }
      }
    }
    visiting.remove(action);
    return depth[action] = d;
  }

  return shares.entries.toList()
    ..sort((a, b) => depthOf(a.key, {}).compareTo(depthOf(b.key, {})));
}

/// The next level where rates change, for each skill [solution] trains.
Map<Skill, int> _boundaries(
  GlobalState state,
  Goal goal,
  StageLpSolution solution,
  List<ShopPurchase> pending,
) => {
  for (final skill in {for (final a in solution.ticksByAction.keys) a.skill})
    skill: ?nextRateBoundary(state, skill, goal, pending),
};

/// Sells the surplus and buys every planned purchase it then affords,
/// cheapest first.
GlobalState _buyAffordable(
  GlobalState state,
  List<ShopPurchase> pending,
  List<ShopPurchase> purchased,
  Set<MelvorId> keep,
) {
  var s = state;
  while (true) {
    final next = cheapestEligible(s, pending);
    if (next == null || s.gp + _surplusValue(s, keep) < next.cost) return s;
    if (s.gp < next.cost) s = _sell(s, keep);
    s = s.addCurrency(Currency.gp, -next.cost);
    s = s.copyWith(shop: s.shop.withPurchase(next.purchase.id));
    pending.remove(next.purchase);
    purchased.add(next.purchase);
  }
}

/// GP the bank would sell for, keeping [keep].
int _surplusValue(GlobalState state, Set<MelvorId> keep) => state
    .inventory
    .items
    .where((stack) => !keep.contains(stack.item.id))
    .fold(0, (total, stack) => total + stack.sellsFor);

/// Sells everything in the bank but [keep].
GlobalState _sell(GlobalState state, Set<MelvorId> keep) => state.sellItems([
  for (final stack in state.inventory.items)
    if (!keep.contains(stack.item.id)) stack,
]);
