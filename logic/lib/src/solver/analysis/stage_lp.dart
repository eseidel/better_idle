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
/// as a source of herbs). An input the shop sells on its own (Leather,
/// summoning shards) also gets a buy column ([shopSourcesOf]). When GP is
/// needed, to hold or to buy with, each item an action makes gets a sell
/// column and every unlocked action is a candidate earner. Rows are XP
/// needed per skill, one balance row per item used or sold (made plus bought
/// plus banked covers used plus sold plus spent), and one row per currency:
///
///     minimize   sum_a t_a + eps * (sum_j s_j + sum_p b_p)
///     subject to sum_a t_a * xp_ai                    >= xp needed_i
///                sum_a t_a * (made_aj - used_aj) - s_j
///                  + sum_p b_p * (gets_pj - pays_pj)  >= -banked_j
///                sum_a t_a * gp_a + sum_j s_j * price_j
///                  - sum_p b_p * cost_p               >= gp needed - gp
///
/// Selling and buying are instant in the game, so their columns cost only
/// `eps`. A currency nothing in the LP earns (slayer coins) is a row too,
/// so the bank's balance bounds what it buys.
library;

import 'dart:math';

import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/shop.dart';
import 'package:logic/src/solver/analysis/estimate_rates.dart' show Rates;
import 'package:logic/src/solver/analysis/farming_rates.dart';
import 'package:logic/src/solver/analysis/feasibility.dart';
import 'package:logic/src/solver/analysis/planned_action.dart';
import 'package:logic/src/solver/analysis/skill_goal_lp.dart' show SkillGoalLp;
import 'package:logic/src/solver/core/goal.dart';
import 'package:logic/src/solver/lp/covering_lp.dart';
import 'package:logic/src/solver/prof.dart';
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
    this.bought = const {},
    this.plotTicks = const {},
  });

  /// Ticks to earn everything asked, at the measured rates.
  final double ticks;

  /// Plot-ticks of growing each crop (with its compost): a crop grows in
  /// a plot while the player does the actions, so this is bounded by the
  /// unlocked plots times [ticks], not by the actions' time. When only
  /// crops need time, [ticks] includes the wait for them.
  final Map<CropRates, double> plotTicks;

  /// Ticks spent on each action; actions with no time are absent. This is
  /// the time share that guides which activities a plan should try.
  final Map<PlannedAction, double> ticksByAction;

  /// Items sold toward the GP row, by count.
  final Map<MelvorId, double> sold;

  /// Shop purchases made for inputs, by number of purchases.
  final Map<ShopPurchase, double> bought;

  /// Shadow price of each skill's XP: ticks saved per XP no longer needed.
  final Map<Skill, double> ticksPerXp;

  /// Shadow price of GP: ticks saved per GP no longer needed; zero when the
  /// LP has no GP row.
  final double ticksPerGp;
}

/// The cost of each [purchase] from [state] by currency, or null if any
/// part of it can't be bought there: a requirement unmet, a buy limit, or
/// a price the bank can't meet in a currency nothing in the LP earns.
Map<Currency, int>? _currencyCost(GlobalState state, ShopPurchase purchase) {
  if (state.shopPurchasesRemaining(purchase) != null) return null;
  for (final r in [
    ...purchase.unlockRequirements,
    ...purchase.purchaseRequirements,
  ]) {
    if (!r.isMet(state)) return null;
  }
  final costs = <Currency, int>{};
  for (final (currency, amount) in purchase.cost.currencyCosts(
    bankSlotsPurchased: state.shop.bankSlotsPurchased,
    hasMerchantsPermit: state.hasMerchantsPermit,
  )) {
    if (currency != Currency.gp && state.currency(currency) < amount) {
      return null;
    }
    costs[currency] = (costs[currency] ?? 0) + amount;
  }
  return costs;
}

/// The shop purchases [state] can buy [item] from, with their prices by
/// currency: requirements met, no buy limit, and any currency but GP (which
/// the LP can earn) already in the bank.
Iterable<({ShopPurchase purchase, Map<Currency, int> cost})> buyableSourcesOf(
  GlobalState state,
  MelvorId item,
) sync* {
  for (final purchase in shopSourcesOf(state.registries, item)) {
    final cost = _currencyCost(state, purchase);
    if (cost == null) continue;
    // A purchase that sells back for its price would be free GP; the game
    // prices them all above their sale value, but don't trust it.
    final resale =
        state.registries.items.byId(item).sellsFor *
        purchase.contains.items.single.quantity;
    final gp = cost[Currency.gp];
    if (gp == null || gp > resale) yield (purchase: purchase, cost: cost);
  }
}

/// Cost of selling or buying one item: instant in the game, but a column
/// needs a positive cost for the covering LP.
const _tradeCost = 1e-6;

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

/// A row of the stage LP.
@immutable
sealed class _Row {
  const _Row();
}

@immutable
class _XpRow extends _Row {
  const _XpRow(this.skill);
  final Skill skill;
  @override
  bool operator ==(Object other) => other is _XpRow && other.skill == skill;
  @override
  int get hashCode => skill.hashCode;
}

@immutable
class _ItemRow extends _Row {
  const _ItemRow(this.item);
  final MelvorId item;
  @override
  bool operator ==(Object other) => other is _ItemRow && other.item == item;
  @override
  int get hashCode => item.hashCode;
}

@immutable
class _CurrencyRow extends _Row {
  const _CurrencyRow(this.currency);
  final Currency currency;
  @override
  bool operator ==(Object other) =>
      other is _CurrencyRow && other.currency == currency;
  @override
  int get hashCode => currency.hashCode;
}

const _gpRow = _CurrencyRow(Currency.gp);

/// Plot-ticks available in one farming category: every tick that passes
/// gives each unlocked plot one, and every crop column uses them.
@immutable
class _PlotRow extends _Row {
  const _PlotRow(this.categoryId);
  final MelvorId categoryId;
  @override
  bool operator ==(Object other) =>
      other is _PlotRow && other.categoryId == categoryId;
  @override
  int get hashCode => categoryId.hashCode;
}

/// A column of the stage LP: what one unit of it adds to each row.
typedef _Column = ({double cost, Map<_Row, double> entries});

/// Solves the stage program from [state] for [xpNeeded] XP per skill and
/// [gpNeeded] GP in hand (counting the GP the state already has), with
/// [itemsNeeded] in the bank at the end (counting what it holds), without
/// the actions in [exclude] and without buying the items in [noBuy].
///
/// Returns null when the actions unlocked now can't earn it: a skill with no
/// unlocked action, or an input that nothing unlocked makes, the shop
/// doesn't sell and the bank holds too little of.
StageLpSolution? solveStageLp(
  GlobalState state, {
  Map<Skill, double> xpNeeded = const {},
  int gpNeeded = 0,
  Set<PlannedAction> exclude = const {},
  Set<MelvorId> noBuy = const {},
  Map<MelvorId, int> itemsNeeded = const {},
}) => prof('stageLp', () => _solveStageLp(state, xpNeeded: xpNeeded, gpNeeded: gpNeeded, exclude: exclude, noBuy: noBuy, itemsNeeded: itemsNeeded));

StageLpSolution? _solveStageLp(
  GlobalState state, {
  Map<Skill, double> xpNeeded = const {},
  int gpNeeded = 0,
  Set<PlannedAction> exclude = const {},
  Set<MelvorId> noBuy = const {},
  Map<MelvorId, int> itemsNeeded = const {},
}) {
  final gpShort = max(0, gpNeeded - state.gp);
  final skills = [
    for (final MapEntry(:key, :value) in xpNeeded.entries)
      if (value > 0) key,
  ];
  final itemsShort = {
    for (final MapEntry(:key, :value) in itemsNeeded.entries)
      if (value > state.inventory.countById(key)) key,
  };
  if (skills.isEmpty && gpShort == 0 && itemsShort.isEmpty) {
    return const StageLpSolution(
      ticks: 0,
      ticksByAction: {},
      sold: {},
      ticksPerXp: {},
      ticksPerGp: 0,
    );
  }

  // Columns: unlocked actions, the unlocked producers of their inputs, and
  // the shop purchases of inputs nothing unlocked makes enough of.
  final rates = <PlannedAction, Rates>{};
  final buys = <ShopPurchase, Map<Currency, int>>{};
  void addBuys(MelvorId item) {
    if (noBuy.contains(item)) return;
    for (final (:purchase, :cost) in buyableSourcesOf(state, item)) {
      buys.putIfAbsent(purchase, () => cost);
    }
  }

  void add(PlannedAction action, int depth) {
    if (!action.isUnlocked(state) ||
        rates.containsKey(action) ||
        exclude.contains(action)) {
      return;
    }
    final r = action.rates(state);
    if (r.xpPerTickBySkill.isEmpty && r.itemFlowsPerTick.isEmpty) return;
    rates[action] = r;
    if (depth >= _maxChainDepth) return;
    for (final input in r.itemsConsumedPerTick.keys) {
      addBuys(input);
      for (final producer in plannedProducersOf(state, input)) {
        add(producer, depth + 1);
      }
    }
  }

  for (final skill in skills) {
    for (final action in plannedActionsFor(state, skill)) {
      add(action, 0);
    }
  }
  for (final item in itemsShort) {
    addBuys(item);
    for (final producer in plannedProducersOf(state, item)) {
      add(producer, 1);
    }
  }
  // Crops grow in plots beside the actions: for Farming XP, or for an
  // input (herbs) the actions use.
  final consumed = {
    for (final r in rates.values) ...r.itemsConsumedPerTick.keys,
    ...itemsShort,
  };
  final crops = <CropRates>[
    if (skills.contains(Skill.farming) ||
        consumed.any((id) => isCropProduct(state.registries, id)))
      for (final choice in FarmingColumns(state).choices)
        if (skills.contains(Skill.farming) ||
            consumed.contains(choice.crop.productId))
          choice,
  ];
  // Seeds and compost: made, bought, or bought with items (Weird Gloop
  // takes Compost and Rune Essence).
  void addInput(MelvorId item, int depth) {
    addBuys(item);
    for (final producer in plannedProducersOf(state, item)) {
      add(producer, depth);
    }
  }

  for (final input in {for (final c in crops) ...c.usedPerPlotTick.keys}) {
    addInput(input, 1);
    for (final purchase in shopSourcesOf(state.registries, input)) {
      for (final paid in purchase.cost.items) {
        addInput(paid.itemId, 2);
      }
    }
  }

  // With GP to earn, to hold or to buy inputs with, anything that pays is a
  // candidate, not only the goal's skills: thieving or selling another
  // skill's output may fund it faster.
  final needsGp =
      gpShort > 0 || buys.values.any((c) => c.containsKey(Currency.gp));
  if (needsGp) {
    for (final skill in Skill.values) {
      for (final action in plannedActionsFor(state, skill)) {
        add(action, _maxChainDepth);
      }
    }
  }
  // Each plot row is fed by time: every action column (and the wait
  // column) gives each category its unlocked plots per tick.
  final plotCounts = crops.isEmpty
      ? const <MelvorId, int>{}
      : unlockedPlotCounts(state);
  final plotRows = {
    for (final choice in crops)
      _PlotRow(choice.crop.categoryId): plotCounts[choice.crop.categoryId]!
          .toDouble(),
  };

  final columns = <_Column>[];
  final actions = rates.keys.toList();
  for (final a in actions) {
    final r = rates[a]!;
    columns.add((
      cost: 1,
      entries: {
        for (final MapEntry(:key, :value) in r.xpPerTickBySkill.entries)
          _XpRow(key): value,
        for (final id in {
          ...r.itemFlowsPerTick.keys,
          ...r.itemsConsumedPerTick.keys,
        })
          _ItemRow(id):
              (r.itemFlowsPerTick[id] ?? 0) - (r.itemsConsumedPerTick[id] ?? 0),
        if (needsGp && r.directGpPerTick > 0) _gpRow: r.directGpPerTick,
        ...plotRows,
      },
    ));
  }
  final sellable = <MelvorId>[
    if (needsGp) ...{
      for (final id in {
        for (final r in rates.values) ...r.itemFlowsPerTick.keys,
        for (final c in crops) ...c.madePerPlotTick.keys,
      })
        if (state.registries.items.byId(id).sellsFor > 0) id,
    },
  ];
  for (final id in sellable) {
    columns.add((
      cost: _tradeCost,
      entries: {
        _ItemRow(id): -1,
        _gpRow: state.registries.items.byId(id).sellsFor.toDouble(),
      },
    ));
  }
  final bought = buys.keys.toList();
  for (final p in bought) {
    final gets = p.contains.items.single;
    final entries = <_Row, double>{
      _ItemRow(gets.itemId): gets.quantity.toDouble(),
    };
    for (final paid in p.cost.items) {
      entries[_ItemRow(paid.itemId)] =
          (entries[_ItemRow(paid.itemId)] ?? 0) - paid.quantity;
    }
    for (final MapEntry(:key, :value) in buys[p]!.entries) {
      entries[_CurrencyRow(key)] = -value.toDouble();
    }
    columns.add((cost: _tradeCost, entries: entries));
  }
  // Planting and harvesting take no time; the plots bound the crops.
  for (final c in crops) {
    columns.add((
      cost: _tradeCost,
      entries: {
        const _XpRow(Skill.farming): c.xpPerPlotTick,
        for (final id in {...c.madePerPlotTick.keys, ...c.usedPerPlotTick.keys})
          _ItemRow(id):
              (c.madePerPlotTick[id] ?? 0) - (c.usedPerPlotTick[id] ?? 0),
        _PlotRow(c.crop.categoryId): -1,
      },
    ));
  }
  // Waiting for crops: time that passes with nothing else to do.
  final waits = plotRows.isNotEmpty;
  if (waits) columns.add((cost: 1, entries: plotRows));

  // Rows: XP per skill, then every item and currency a column touches. An
  // item only made (not used, sold or bought) constrains nothing.
  final rowList = <_Row>[
    for (final s in skills) _XpRow(s),
    for (final item in itemsShort) _ItemRow(item),
  ];
  final seen = <_Row>{...rowList};
  for (final c in columns) {
    for (final MapEntry(key: row, value: v) in c.entries.entries) {
      if (row is _XpRow || seen.contains(row)) continue;
      if (row is _ItemRow && v >= 0) continue;
      if (seen.add(row)) rowList.add(row);
    }
  }
  if (gpShort > 0 && seen.add(_gpRow)) rowList.add(_gpRow);
  // A plot row is touched first by an action column, with a positive entry.
  for (final row in plotRows.keys) {
    if (seen.add(row)) rowList.add(row);
  }

  double demand(_Row row) => switch (row) {
    _XpRow(:final skill) => xpNeeded[skill]!,
    _ItemRow(:final item) =>
      (itemsNeeded[item] ?? 0) - state.inventory.countById(item).toDouble(),
    _CurrencyRow(currency: Currency.gp) => (gpNeeded - state.gp).toDouble(),
    _CurrencyRow(:final currency) => -state.currency(currency).toDouble(),
    _PlotRow() => 0,
  };

  final rowIndex = {for (var i = 0; i < rowList.length; i++) rowList[i]: i};
  profCounts['cols'] = (profCounts['cols'] ?? 0) + columns.length;
  profCounts['rows'] = (profCounts['rows'] ?? 0) + rowList.length;
  final result = prof('simplex', () => solveSparseCoveringLp(
    costs: [for (final c in columns) c.cost],
    columns: [
      for (final c in columns)
        {
          // An item only made, never used, has no row.
          for (final MapEntry(key: row, value: v) in c.entries.entries)
            if (v != 0) ?rowIndex[row]: v,
        },
    ],
    demands: [for (final row in rowList) demand(row)],
  ));
  final gpRowIndex = rowList.indexOf(_gpRow);
  final cropStart = actions.length + sellable.length + bought.length;
  final waitIndex = cropStart + crops.length;
  return switch (result) {
    CoveringLpInfeasible() => null,
    CoveringLpSolution(:final allocation, :final shadowPrices) =>
      StageLpSolution(
        ticks: [
          for (var j = 0; j < actions.length; j++) allocation[j],
          if (waits) allocation[waitIndex],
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
        bought: {
          for (var j = 0; j < bought.length; j++)
            if (allocation[actions.length + sellable.length + j] > _minShare)
              bought[j]: allocation[actions.length + sellable.length + j],
        },
        ticksPerXp: {
          for (var i = 0; i < skills.length; i++) skills[i]: shadowPrices[i],
        },
        ticksPerGp: gpRowIndex < 0 ? 0 : shadowPrices[gpRowIndex],
        plotTicks: {
          for (var j = 0; j < crops.length; j++)
            if (allocation[cropStart + j] > _minShare)
              crops[j]: allocation[cropStart + j],
        },
      ),
  };
}

/// Allocations below this many ticks are numerical noise, not a share.
const _minShare = 1e-6;
