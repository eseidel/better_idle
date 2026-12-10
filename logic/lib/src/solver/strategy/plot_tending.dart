/// Tending farming plots for the controller: harvesting what is ready and
/// planting what the stage LP grows.
///
/// The stage LP gives each crop (with its compost) a number of plot-ticks;
/// over a stage of `T` ticks that is `plotTicks / T` plots on average. The
/// controller tends at the start of each round and whenever a crop becomes
/// ready, filling each empty plot with the crop furthest below its share.
library;

import 'dart:math';

import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/solver/analysis/farming_rates.dart';
import 'package:logic/src/solver/analysis/feasibility.dart' show shopSourcesOf;
import 'package:logic/src/solver/analysis/planned_action.dart';
import 'package:logic/src/solver/analysis/stage_lp.dart';
import 'package:logic/src/state.dart';

/// Whether some planted plot in [state] is ready to harvest.
bool anyCropReady(GlobalState state) =>
    state.plotStates.values.any((plot) => plot.isReadyToHarvest);

/// The seeds and compost [solution]'s crops are planted with, and what the
/// shop takes for that compost (Weird Gloop costs Compost and Rune
/// Essence), which the controller must not sell.
Set<MelvorId> cropInputs(GlobalState state, StageLpSolution solution) => {
  for (final crop in solution.plotTicks.keys) ...{
    ...crop.usedPerPlotTick.keys,
    if (crop.compost case final compost?)
      for (final purchase in shopSourcesOf(state.registries, compost.id))
        for (final paid in purchase.cost.items) paid.itemId,
  },
};

/// [state] with every ready plot harvested and every empty unlocked plot
/// planted with [solution]'s crops, each plot going to the crop furthest
/// below its share of its category's plots.
///
/// A plot whose crop has no seeds in the bank stays empty. Compost the bank
/// lacks is bought from the shop. Without enough of it the plot waits, so
/// a later tending (after the round has made what the compost costs) plants
/// it fully composted, unless [partialCompost], which plants with what
/// there is rather than leave the plot empty.
GlobalState tendPlots(
  GlobalState state,
  StageLpSolution solution,
  Random random, {
  bool partialCompost = false,
}) {
  var s = state;
  for (final MapEntry(key: plotId, value: plot) in state.plotStates.entries) {
    if (plot.isReadyToHarvest) (s, _) = s.harvestCrop(plotId, random);
  }
  if (solution.plotTicks.isEmpty || solution.ticks <= 0) return s;

  final byCategory = <MelvorId, List<CropRates>>{};
  for (final crop in solution.plotTicks.keys) {
    byCategory.putIfAbsent(crop.crop.categoryId, () => []).add(crop);
  }
  for (final MapEntry(key: categoryId, value: choices) in byCategory.entries) {
    final plots = [
      for (final plot in s.registries.farming.plotsForCategory(categoryId))
        if (s.unlockedPlots.contains(plot.id)) plot.id,
    ];
    final growing = <CropRates, int>{
      for (final choice in choices)
        choice: plots
            .where((id) => s.plotStates[id]?.cropId == choice.crop.id)
            .length,
    };
    for (final plotId in plots) {
      if (!(s.plotStates[plotId]?.isEmpty ?? true)) continue;
      CropRates? best;
      var bestDeficit = 0.0;
      for (final choice in choices) {
        final share = solution.plotTicks[choice]! / solution.ticks;
        final deficit = share - growing[choice]!;
        if (deficit > bestDeficit) {
          best = choice;
          bestDeficit = deficit;
        }
      }
      if (best == null) break;
      final planted = _plant(
        s,
        plotId,
        best,
        random,
        partialCompost: partialCompost,
      );
      if (planted == null) continue;
      s = planted;
      growing[best] = growing[best]! + 1;
    }
  }
  return s;
}

/// [state] with [choice]'s crop planted in the empty [plotId], composted
/// to the plot's limit; null without the seeds, or without the compost
/// unless [partialCompost].
GlobalState? _plant(
  GlobalState state,
  MelvorId plotId,
  CropRates choice,
  Random random, {
  required bool partialCompost,
}) {
  final crop = choice.crop;
  final seed = state.registries.items.byId(crop.seedId);
  if (state.inventory.countOfItem(seed) < state.cropSeedCost(crop)) {
    return null;
  }
  var s = state;
  final compost = choice.compost;
  if (compost != null) {
    final value = compost.compostValue!;
    final short =
        (maxPlotCompost - (s.plotStates[plotId]?.compostApplied ?? 0)) ~/
            value -
        s.inventory.countOfItem(compost);
    for (var i = 0; i < short; i++) {
      final bought = _buy(s, compost, depth: 1);
      if (bought == null) break;
      s = bought;
    }
    if (!partialCompost &&
        s.inventory.countOfItem(compost) <
            (maxPlotCompost - (s.plotStates[plotId]?.compostApplied ?? 0)) ~/
                value) {
      return null;
    }
    while ((s.plotStates[plotId]?.compostApplied ?? 0) + value <=
            maxPlotCompost &&
        s.inventory.countOfItem(compost) > 0) {
      s = s.applyCompost(plotId, compost);
    }
  }
  return s.plantCrop(plotId, crop, random);
}

/// [state] after buying one [item] from the shop, buying the items its
/// price takes first (up to [depth] levels down) when the bank lacks them;
/// null if it can't.
GlobalState? _buy(GlobalState state, Item item, {required int depth}) {
  for (final purchase in shopSourcesOf(state.registries, item.id)) {
    var s = state;
    if (depth > 0) {
      for (final paid in purchase.cost.items) {
        final paidItem = s.registries.items.byId(paid.itemId);
        while (s.inventory.countOfItem(paidItem) < paid.quantity) {
          final bought = _buy(s, paidItem, depth: depth - 1);
          if (bought == null) break;
          s = bought;
        }
      }
    }
    if (!s.resolveShopCost(purchase).canAfford ||
        !s.inventory.canAdd(item, capacity: s.inventoryCapacity)) {
      continue;
    }
    try {
      return s.purchaseShopItem(purchase.id);
    } on Object {
      continue; // A requirement or buy limit the price check doesn't see.
    }
  }
  return null;
}

/// What the bank lacks to plant each of [solution]'s crops once, fully
/// composted: the compost, or when the shop sells it for items (Weird Gloop
/// for Compost and Rune Essence), the items GP can't buy. The controller
/// gives the actions that make them time enough to make these, even when
/// their LP share of a round is a sliver.
Map<MelvorId, int> plantingShortfall(
  GlobalState state,
  StageLpSolution solution,
) {
  final short = <MelvorId, int>{};
  void need(MelvorId item, int count, int depth) {
    final missing = count - state.inventory.countById(item);
    if (missing <= 0) return;
    final purchases = shopSourcesOf(state.registries, item);
    if (purchases.isEmpty) {
      short[item] = (short[item] ?? 0) + missing;
      return;
    }
    if (depth == 0) return;
    final purchase = purchases.first;
    final times = (missing / purchase.contains.items.single.quantity).ceil();
    for (final paid in purchase.cost.items) {
      need(paid.itemId, paid.quantity * times, depth - 1);
    }
  }

  for (final crop in solution.plotTicks.keys) {
    if (crop.compost case final compost?) {
      need(compost.id, maxPlotCompost ~/ compost.compostValue!, 2);
    }
  }
  return short;
}

/// Ticks of [action] from [state] that make [items] (zero for those it
/// doesn't make), at its measured rates.
int ticksToMake(
  GlobalState state,
  PlannedAction action,
  Map<MelvorId, int> items,
) {
  if (items.isEmpty) return 0;
  final flows = action.rates(state).itemFlowsPerTick;
  var ticks = 0.0;
  for (final MapEntry(key: item, value: count) in items.entries) {
    final rate = flows[item] ?? 0;
    if (rate > 0) ticks = max(ticks, count / rate);
  }
  return ticks.ceil();
}
