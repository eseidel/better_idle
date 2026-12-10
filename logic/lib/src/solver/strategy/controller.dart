/// The controller: runs a strategic plan on the engine
/// (doc/solver/redesign.md, section 4).
///
/// The policy comes from the stage LP. Each round solves the LP from the
/// current state and plays its actions in turn on the engine, each for its
/// time share of a round (producers before the actions that use their
/// output). A trained skill reaching an unlock level stops its own actions
/// while the others finish their shares; the round ends early when the next
/// planned investment becomes affordable once the surplus is sold. Then the
/// controller sells, buys and solves again. An investment that costs items
/// (agility obstacles) gets a round of its own that makes them, from the
/// stage LP for those items. Inventory pressure and deaths are handled by
/// the policy (sell the surplus, restart the action), not by replanning.
library;

import 'dart:math';

import 'package:collection/collection.dart';

import 'package:logic/src/consume_ticks.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/shop.dart';
import 'package:logic/src/solver/analysis/planned_action.dart';
import 'package:logic/src/solver/analysis/stage_lp.dart';
import 'package:logic/src/solver/core/goal.dart';
import 'package:logic/src/solver/strategy/investment.dart';
import 'package:logic/src/solver/strategy/investments.dart';
import 'package:logic/src/solver/strategy/plot_tending.dart';
import 'package:logic/src/solver/strategy/projection.dart';
import 'package:logic/src/solver/strategy/unlocks.dart';
import 'package:logic/src/state.dart';
import 'package:logic/src/state_update_builder.dart';
import 'package:logic/src/types/inventory.dart';
import 'package:logic/src/types/time_away.dart' show ActionStopReason;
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
    this.ticksByAction = const {},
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

  /// The investments made, in order.
  final List<Investment> purchased;

  /// Game ticks spent on each action, to compare with the plan's
  /// ([Projection.ticksByAction]).
  final Map<PlannedAction, int> ticksByAction;

  /// Why the run stopped short of the goal, if it did.
  final String? failure;

  bool get goalReached => failure == null;
}

/// Plans [goal] from [state] with [planInvestments] and runs the plan on
/// the engine until the goal is reached or [maxTicks] pass.
/// A [given] plan is run instead of planning one.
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
  StrategicPlan? given,
}) {
  final plan = given ?? planInvestments(state, goal);
  if (plan == null) {
    return StrategicRun(
      plan: null,
      state: state,
      ticks: 0,
      solves: 0,
      purchased: const [],
      failure:
          whyCannotPlan(state, goal) ??
          'the stage LP cannot reach the goal from here',
    );
  }
  final pending = [for (final p in plan.purchases) p.purchase];
  final purchased = <Investment>[];
  var s = state;
  var ticks = 0;
  var solves = 0;
  var idleRounds = 0;
  // Actions the engine wouldn't run at full health (a thieving target that
  // can hit harder than the player's HP); the LP solves without them.
  final refused = <PlannedAction>{};
  final ticksByAction = <PlannedAction, int>{};

  StrategicRun finish([String? failure]) => StrategicRun(
    plan: plan,
    state: s,
    ticks: ticks,
    solves: solves,
    purchased: purchased,
    ticksByAction: ticksByAction,
    failure: failure,
  );

  while (!goal.isSatisfied(s)) {
    if (ticks >= maxTicks) return finish('ran out of ticks ($maxTicks)');
    final active = activeGoal(s, goal, plan.milestones);

    // The LP is fractional: it may plan to finish on a partial batch the
    // bank can't start (2 bars where a platebody takes 5). After a round
    // with no progress, solve as if the bank were empty so producers get
    // time again.
    final lpState = idleRounds == 0
        ? s
        : s.copyWith(inventory: Inventory.empty(s.registries.items));
    // The next investment, once the GP covers it, may need items made
    // first: then this round makes them.
    var next = cheapestEligible(s, pending);
    var making = const <MelvorId, int>{};
    StageLpSolution? solution;
    // An investment whose items nothing unlocked makes yet waits; the
    // round trains on.
    Investment? waiting;
    if (next != null &&
        s.gp + _surplusValue(s, const {}) >= next.cost &&
        !_holds(s, next.purchase.itemCost(s))) {
      making = next.purchase.itemCost(s);
      solution = solveStageLp(
        s,
        itemsNeeded: making,
        exclude: refused,
        noBuy: plan.noBuy,
      );
      solves++;
      if (solution == null) {
        making = const {};
        waiting = next.purchase;
      }
    }
    if (making.isEmpty) {
      solution = solveStageLp(
        lpState,
        xpNeeded: xpNeededFor(s, active),
        exclude: refused,
        noBuy: plan.noBuy,
      );
      solves++;
    }
    if (solution == null) {
      // A goal skill can't start yet: train what unlocks its inputs.
      final unblocked = unblockedXpNeeded(lpState, active);
      if (unblocked != null) {
        solution = solveStageLp(
          lpState,
          xpNeeded: unblocked,
          exclude: refused,
          noBuy: plan.noBuy,
        );
        solves++;
      }
    }
    if (solution == null && next != null && waiting == null) {
      // The goal can't train until an investment is made (Agility before
      // its first obstacle): make it if the bank covers it, else earn what
      // it costs.
      final bought = _buyAffordable(s, pending, purchased, const {});
      if (!identical(bought, s)) {
        s = bought;
        continue;
      }
      solution = solveStageLp(
        s,
        gpNeeded: next.cost,
        exclude: refused,
        noBuy: plan.noBuy,
      );
      solves++;
    }
    if (solution == null ||
        (solution.ticksByAction.isEmpty && solution.plotTicks.isEmpty)) {
      return finish('the stage LP cannot reach the goal from here');
    }
    // The LP is fractional about GP too: it may fund Leather by selling the
    // gloves the Leather makes, which takes GP to start. When the bank
    // can't pay for one of each input the LP buys, earn that first with
    // what pays without them.
    final startup = _startupGp(s, solution.bought);
    if (startup > s.gp + _surplusValue(s, _inputsOf(s, solution))) {
      final capital = solveStageLp(
        s,
        gpNeeded: startup,
        exclude: refused,
        noBuy: plan.noBuy,
      );
      solves++;
      if (capital != null && capital.ticksByAction.isNotEmpty) {
        solution = capital;
      }
    }
    final keep = {
      ..._inputsOf(s, solution),
      ...cropInputs(s, solution),
      if (next != null) ...next.purchase.itemCost(s).keys,
    };
    s = _buyAffordable(s, pending, purchased, keep);
    s = tendPlots(s, solution, random);

    // A round ends where the projection's stage would: at the first level
    // that changes rates. Making a later stage's inputs now would bank the
    // wrong ones (Normal Logs where Oak will be burnt).
    final untilLevel = StageFlows(s, solution).untilLevel(active, pending);
    final round = [
      solution.ticks,
      roundTicks.toDouble(),
      if (untilLevel != null) max(untilLevel.ticks, minRoundTicks),
    ].reduce(min);
    final boundaries = _boundaries(s, active, solution, pending);
    next = cheapestEligible(s, pending);
    // A level that changes a skill's rates stops that skill's actions; the
    // rest still run their shares. Ending the round there instead starved
    // a consumer behind its producer: fishing reached each Fishing level
    // before cooking ran, round after round (#874).
    bool levelReached(GlobalState now, Skill skill) {
      final level = boundaries[skill];
      return level != null && now.skillState(skill).skillLevel >= level;
    }

    // A ready crop ends the round too, so the next one harvests and
    // replants.
    bool ready(GlobalState now) =>
        anyCropReady(now) ||
        (making.isNotEmpty
            ? _holds(now, making)
            : next != null &&
                  next.purchase != waiting &&
                  now.gp + _surplusValue(now, keep) >= next.cost);

    var progressed = false;
    // What the plots wait on (compost's ingredients) gets made this round.
    final shortfall = plantingShortfall(s, solution);
    for (final MapEntry(key: action, value: share) in _producersFirst(
      s,
      solution.ticksByAction,
      {for (final p in solution.bought.keys) p.contains.items.single.itemId},
    )) {
      // At least two completions: switching actions loses the one in
      // progress, so slivers of time would make no progress at all.
      final budget = [
        2 * action.meanTicks(s),
        (share / solution.ticks * round).round(),
        ticksToMake(s, action, shortfall),
      ].reduce(max);
      if (levelReached(s, action.skill)) continue;
      bool stop(GlobalState now) =>
          levelReached(now, action.skill) || ready(now);
      s = _buyInputs(s, action, budget, solution.bought, keep);
      final ran = _run(s, action, budget, stop, random);
      if (ran == null) continue;
      if (action case PlannedSkillAction(action: ThievingAction())
          when ran.ticks == 0 &&
              !stop(s) &&
              ran.state.playerHp >= ran.state.maxPlayerHp) {
        refused.add(action);
        continue;
      }
      s = ran.state;
      // A fight's drops wait in the loot container; bank them to sell.
      if (s.loot.isNotEmpty) {
        s = (StateUpdateBuilder(s)..collectAllLoot()).build();
      }
      ticks += ran.ticks;
      ticksByAction[action] = (ticksByAction[action] ?? 0) + ran.ticks;
      if (ran.ticks > 0) progressed = true;
      if (s.inventoryUsed >= s.inventoryCapacity - 1) s = _sell(s, keep);
      if (ready(s)) break;
    }
    // The round has made what compost costs; plant what waited for it, and
    // plant the rest with what there is rather than leave plots empty.
    s = tendPlots(s, solution, random, partialCompost: true);
    // The rest of the round waits for crops, when the LP has time with no
    // action (a Farming goal with nothing else to train).
    final waitTicks = solution.ticks - solution.ticksByAction.values.sum;
    if (waitTicks > 1 && !ready(s)) {
      final waited = _wait(
        s,
        max(1, (waitTicks / solution.ticks * round).round()),
        ready,
        random,
      );
      s = waited.state;
      ticks += waited.ticks;
      if (waited.ticks > 0) progressed = true;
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
  PlannedAction action,
  int ticks,
  StopCondition stop,
  Random random,
) {
  // A failed steal stuns, and no action starts or stops until it wears off.
  var current = state;
  var waited = 0;
  if (current.isStunned && !action.isRunning(current)) {
    final waiting = StateUpdateBuilder(current);
    consumeTicksUntil(
      waiting,
      random: random,
      stopCondition: (now) => !now.isStunned,
      maxTicks: ticks,
    );
    current = waiting.build();
    waited = waiting.ticksElapsed;
  }
  GlobalState started;
  try {
    started = action.isRunning(current)
        ? current
        : action.start(
            current.activeActivity == null ? current : current.clearAction(),
            random: random,
          );
  } on Object {
    return waited > 0 ? (state: current, ticks: waited) : null;
  }
  var now = started;
  var ran = 0;
  while (ran < ticks) {
    final builder = StateUpdateBuilder(now);
    consumeTicksUntil(
      builder,
      random: random,
      // Once the action stops (its inputs ran out) only HP regenerates;
      // the round's other actions make better use of the time.
      stopCondition: (s) => stop(s) || !action.isRunning(s),
      maxTicks: ticks - ran,
    );
    now = builder.build();
    ran += builder.ticksElapsed;
    // A failed steal can kill; the player revives at a fifth of their HP
    // and, with nothing equipped, loses nothing. Carry on stealing.
    if (builder.stopReason != ActionStopReason.playerDied ||
        builder.ticksElapsed == 0 ||
        stop(now)) {
      break;
    }
    try {
      now = action.start(now, random: random);
    } on Object {
      break;
    }
  }
  return (state: now, ticks: waited + ran);
}

/// [state] with no action for up to [ticks] while crops grow, stopping
/// early when [stop] holds.
({GlobalState state, int ticks}) _wait(
  GlobalState state,
  int ticks,
  StopCondition stop,
  Random random,
) {
  final builder = StateUpdateBuilder(
    state.activeActivity == null ? state : state.clearAction(),
  );
  consumeTicksUntil(
    builder,
    random: random,
    stopCondition: stop,
    maxTicks: ticks,
  );
  return (state: builder.build(), ticks: builder.ticksElapsed);
}

/// [shares] in production order: an action after every action in [shares]
/// that makes its inputs (ore before bars before daggers), so a round makes
/// what its consumers need before they run.
Iterable<MapEntry<PlannedAction, double>> _producersFirst(
  GlobalState state,
  Map<PlannedAction, double> shares,
  Set<MelvorId> bought,
) {
  final depth = <PlannedAction, int>{};
  int depthOf(PlannedAction action, Set<PlannedAction> visiting) {
    final known = depth[action];
    if (known != null) return known;
    if (!visiting.add(action)) return 0; // A cycle; break it anywhere.
    var d = 0;
    for (final input in action.inputs(state).keys) {
      for (final producer in shares.keys) {
        if (producer != action &&
            producer.rates(state).itemFlowsPerTick.containsKey(input)) {
          d = max(d, depthOf(producer, visiting) + 1);
        }
      }
    }
    visiting.remove(action);
    return depth[action] = d;
  }

  // Actions that use bought inputs go last, after the round has earned the
  // GP to buy them.
  int order(PlannedAction action) =>
      depthOf(action, {}) +
      (action.inputs(state).keys.any(bought.contains) ? shares.length : 0);
  return shares.entries.toList()
    ..sort((a, b) => order(a.key).compareTo(order(b.key)));
}

/// The next level where rates change, for each skill [solution] trains.
Map<Skill, int> _boundaries(
  GlobalState state,
  Goal goal,
  StageLpSolution solution,
  List<Investment> pending,
) => {
  for (final skill in {
    for (final a in solution.ticksByAction.keys) a.skill,
    if (solution.plotTicks.isNotEmpty) Skill.farming,
  })
    skill: ?nextRateBoundary(state, skill, goal, pending),
};

/// Sells the surplus and makes every planned investment it then affords,
/// cheapest first, as long as the bank holds the items each costs.
GlobalState _buyAffordable(
  GlobalState state,
  List<Investment> pending,
  List<Investment> purchased,
  Set<MelvorId> keep,
) {
  var s = state;
  while (true) {
    final next = cheapestEligible(s, pending);
    if (next == null ||
        s.gp + _surplusValue(s, keep) < next.cost ||
        !_holds(s, next.purchase.itemCost(s))) {
      return s;
    }
    if (s.gp < next.cost) s = _sell(s, keep);
    s = next.purchase.buy(s);
    pending.remove(next.purchase);
    purchased.add(next.purchase);
  }
}

/// Whether [state]'s bank holds [items].
bool _holds(GlobalState state, Map<MelvorId, int> items) =>
    items.entries.every((e) => state.inventory.countById(e.key) >= e.value);

/// Buys from the shop the inputs of [action] that [bought] says to buy,
/// enough for [ticks] of it beyond what the bank holds, as far as the GP
/// (after selling the surplus) covers.
GlobalState _buyInputs(
  GlobalState state,
  PlannedAction action,
  int ticks,
  Map<ShopPurchase, double> bought,
  Set<MelvorId> keep,
) {
  if (bought.isEmpty) return state;
  var s = state;
  final completions = (ticks / max(1, action.meanTicks(s))).ceil();
  for (final MapEntry(key: id, value: perCompletion)
      in action.inputs(s).entries) {
    for (final purchase in bought.keys) {
      final gets = purchase.contains.items.single;
      if (gets.itemId != id) continue;
      final short = completions * perCompletion - s.inventory.countById(id);
      var count = (short / gets.quantity).ceil();
      if (count <= 0) break;
      if (s.gp < count * _gpPrice(s, purchase)) s = _sell(s, keep);
      final item = s.registries.items.byId(id);
      for (; count > 0; count--) {
        if (!s.resolveShopCost(purchase).canAfford ||
            !s.inventory.canAdd(item, capacity: s.inventoryCapacity)) {
          break;
        }
        s = s.purchaseShopItem(purchase.id);
      }
      break;
    }
  }
  return s;
}

/// The inputs of the actions [solution] spends time on.
Set<MelvorId> _inputsOf(GlobalState state, StageLpSolution solution) => {
  for (final a in solution.ticksByAction.keys) ...a.inputs(state).keys,
};

/// The GP part of [purchase]'s price.
int _gpPrice(GlobalState state, ShopPurchase purchase) => [
  for (final (currency, amount) in purchase.cost.currencyCosts(
    bankSlotsPurchased: state.shop.bankSlotsPurchased,
    hasMerchantsPermit: state.hasMerchantsPermit,
  ))
    if (currency == Currency.gp) amount,
].fold(0, (a, b) => a + b);

/// GP for one of each purchase in [bought].
int _startupGp(GlobalState state, Map<ShopPurchase, double> bought) =>
    bought.keys.fold(0, (total, p) => total + _gpPrice(state, p));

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
