import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/solver/analysis/farming_rates.dart';
import 'package:logic/src/solver/analysis/stage_lp.dart';
import 'package:logic/src/solver/core/goal.dart';
import 'package:logic/src/solver/strategy/controller.dart';
import 'package:logic/src/solver/strategy/investment.dart';
import 'package:logic/src/solver/strategy/investments.dart';
import 'package:logic/src/solver/strategy/plot_tending.dart';
import 'package:logic/src/solver/strategy/projection.dart';
import 'package:logic/src/solver/strategy/unlocks.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

void main() {
  late GlobalState fresh;

  /// Thieving 45: Bob the Farmer (level 39) drops the allotment seeds.
  late GlobalState farmer;
  const farming10 = ReachSkillLevelGoal(Skill.farming, 10);

  setUpAll(() async {
    await loadTestRegistries();
    fresh = GlobalState.empty(testRegistries);
    farmer = fresh.addSkillXp(Skill.thieving, startXpForLevel(45));
  });

  StageLpSolution farmingLp() =>
      solveStageLp(farmer, xpNeeded: xpNeededFor(farmer, farming10))!;

  group('stage LP', () {
    test('grows crops for Farming XP, bounded by the unlocked plots', () {
      final lp = farmingLp();
      expect(lp.plotTicks, isNotEmpty);
      final plots = unlockedPlotCounts(farmer);
      final used = <MelvorId, double>{};
      for (final MapEntry(key: crop, value: plotTicks)
          in lp.plotTicks.entries) {
        used[crop.crop.categoryId] =
            (used[crop.crop.categoryId] ?? 0) + plotTicks;
      }
      for (final MapEntry(:key, :value) in used.entries) {
        expect(value, lessThanOrEqualTo(plots[key]! * lp.ticks + 1));
      }
      // The XP comes from the crops: plot-ticks times XP per plot-tick.
      final xp = lp.plotTicks.entries.fold<double>(
        0,
        (total, e) => total + e.value * e.key.xpPerPlotTick,
      );
      expect(xp, closeTo(xpNeededFor(farmer, farming10)[Skill.farming]!, 1));
    });

    test('buys and makes compost when it pays: Weird Gloop', () {
      final lp = farmingLp();
      final composts = {for (final c in lp.plotTicks.keys) c.compost?.name};
      expect(composts, contains('Weird Gloop'));
      // Its price is 2 Compost and 10 Rune Essence: bought and mined.
      expect(lp.bought.keys.map((p) => p.name), contains('Weird Gloop'));
      expect(
        lp.ticksByAction.keys.map((a) => a.name),
        contains('Rune Essence'),
      );
    });

    test('has no crop columns when nothing needs Farming or crops', () {
      const goal = ReachSkillLevelGoal(Skill.woodcutting, 10);
      final lp = solveStageLp(fresh, xpNeeded: xpNeededFor(fresh, goal))!;
      expect(lp.plotTicks, isEmpty);
    });

    test('grows crops to sell beside the actions when it needs GP', () {
      // Banked seeds, so the crops don't hang on which thief earns GP
      // fastest: Bob the Farmer drops seeds, the Merchant doesn't, and the
      // two are close enough that a change in measured rates flips them.
      final seeds = testRegistries.items.byId(
        const MelvorId('melvorD:Potato_Seed'),
      );
      final seeded = farmer.copyWith(
        inventory: farmer.inventory.adding(ItemStack(seeds, count: 1000)),
      );
      final lp = solveStageLp(seeded, gpNeeded: 1000000)!;
      expect(lp.plotTicks, isNotEmpty);
      final products = {for (final c in lp.plotTicks.keys) c.crop.productId};
      expect(lp.sold.keys.toSet().intersection(products), isNotEmpty);
      // The crops use the time the actions take anyway: no wait.
      final actionTicks = lp.ticksByAction.values.fold<double>(
        0,
        (a, b) => a + b,
      );
      expect(actionTicks, closeTo(lp.ticks, 1));
    });
  });

  test('Farming waits on the Thieving level that drops seeds', () {
    expect(canStart(fresh, Skill.farming), isFalse);
    expect(canStart(farmer, Skill.farming), isTrue);
    expect(unlocksFor(fresh, Skill.farming)!.keys, [Skill.thieving]);
  });

  test('the controller reaches Farming 10 from a fresh state', () {
    final projection = projectGoal(fresh, farming10)!;
    expect(
      projection.stages.map((s) => s.end.toString()),
      contains('Farming 5'),
    );
    final run = runStrategy(fresh, farming10, random: Random(1));
    expect(run.goalReached, isTrue, reason: run.failure);
    // Harvests come in lumps of hours, so the run trails the projection
    // (about 20% here); before compost was made on time it was 60%.
    expect(run.ticks, lessThan(projection.ticks * 1.5));
  });

  group('tendPlots', () {
    late StageLpSolution lp;
    late CropRates choice;
    late MelvorId plotId;
    late Inventory seeds;

    setUpAll(() {
      lp = farmingLp();
      choice = lp.plotTicks.keys.firstWhere((c) => c.compost != null);
      plotId = testRegistries.farming
          .plotsForCategory(choice.crop.categoryId)
          .firstWhere((p) => farmer.unlockedPlots.contains(p.id))
          .id;
      seeds = Inventory.empty(testRegistries.items).adding(
        ItemStack(testRegistries.items.byId(choice.crop.seedId), count: 10),
      );
    });

    test('harvests a ready plot and replants it fully composted', () {
      var state = farmer.copyWith(
        inventory: seeds.adding(ItemStack(choice.compost!, count: 10)),
        plotStates: {
          plotId: PlotState(cropId: choice.crop.id, growthTicksRemaining: 0),
        },
      );
      expect(anyCropReady(state), isTrue);
      state = tendPlots(state, lp, Random(1));
      final planted = state.plotStates[plotId]!;
      expect(planted.cropId, choice.crop.id);
      expect(planted.isGrowing, isTrue);
      expect(planted.compostApplied, maxPlotCompost);
      expect(state.skillState(Skill.farming).xp, greaterThan(0));
    });

    test('leaves a plot empty until the compost is there, '
        'unless told to plant with less', () {
      final state = farmer.copyWith(inventory: seeds, plotStates: const {});
      // No GP and no Rune Essence: no Weird Gloop to be had.
      expect(plantingShortfall(state, lp), isNotEmpty);
      final waited = tendPlots(state, lp, Random(1));
      expect(waited.plotStates[plotId]?.isEmpty ?? true, isTrue);
      final planted = tendPlots(state, lp, Random(1), partialCompost: true);
      expect(planted.plotStates[plotId]!.isGrowing, isTrue);
    });
  });

  group('plot investments', () {
    test('offer the next locked plot of each category', () {
      final names = plotInvestments(fresh).map((p) => p.name).toList();
      // A fresh game has AllotmentPlot1 only (farming.json plots).
      expect(names, containsAll(['AllotmentPlot2', 'HerbPlot1', 'TreePlot1']));
      expect(names, isNot(contains('AllotmentPlot1')));
      expect(names, isNot(contains('AllotmentPlot3')));
    });

    test('cost GP, need their Farming level, and unlock the plot', () {
      final tree = plotInvestments(
        fresh,
      ).firstWhere((p) => p.name == 'TreePlot1');
      expect(tree.gpCost(fresh), 50000);
      expect(tree.levelRequirements(fresh).single.level, 15);
      expect(tree.isEligible(fresh), isFalse);
      final ready = fresh
          .addSkillXp(Skill.farming, startXpForLevel(15))
          .addCurrency(Currency.gp, 50000);
      expect(tree.isEligible(ready), isTrue);
      final bought = tree.buy(ready);
      expect(bought.unlockedPlots, contains(tree.plot.id));
      expect(bought.gp, 0);
      expect(tree.apply(fresh).unlockedPlots, contains(tree.plot.id));
    });

    test('pay back for a Farming goal', () {
      final plan = planInvestments(fresh, farming10)!;
      expect(
        plan.purchases.map((p) => p.purchase.name),
        contains('AllotmentPlot2'),
      );
      expect(plan.projection.ticks, lessThan(plan.baselineTicks));
    });
  });
}
