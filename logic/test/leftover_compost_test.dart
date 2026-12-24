import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Compost a harvest left in an empty plot (compostPreservationChance).
void main() {
  setUpAll(loadTestRegistries);

  late Item compost;
  late Item gloop;
  late FarmingCrop crop;
  late Item seed;
  late List<MelvorId> plots;

  setUp(() {
    compost = testItems.byName('Compost');
    gloop = testItems.byName('Weird Gloop');
    final category = testRegistries.farmingCategories.firstWhere(
      (c) => c.name == 'Allotments',
    );
    crop = testRegistries.farming
        .cropsForCategory(category.id)
        .firstWhere((c) => c.unlockLevel == 1);
    seed = testItems.byId(crop.seedId);
    plots = [
      for (final plot
          in testRegistries.farming.plotsForCategory(category.id).take(2))
        plot.id,
    ];
  });

  /// A farmer whose first plot is empty but holds [left], with plenty of
  /// seeds and both composts.
  GlobalState farmer(List<Item> left, {int composts = 20}) => GlobalState.test(
    testRegistries,
    gp: 100000,
    inventory: Inventory.fromItems(testItems, [
      ItemStack(seed, count: 1000),
      if (composts > 0) ItemStack(compost, count: composts),
      ItemStack(gloop, count: 20),
    ]),
    unlockedPlots: plots.toSet(),
    plotStates: {plots.first: PlotState(compostItems: left)},
  );

  int used(GlobalState before, GlobalState after, Item item) =>
      before.inventory.countOfItem(item) - after.inventory.countOfItem(item);

  test('the game keeps running with compost left in an empty plot', () {
    final state = farmer(
      List.filled(5, compost),
    ).plantCrop(plots.last, crop, Random(0));
    final before = state.plotStates[plots.last]!.growthTicksRemaining!;
    final builder = StateUpdateBuilder(state);
    consumeTicks(builder, 10, random: Random(0));
    final after = builder.build();
    expect(after.plotStates[plots.last]!.growthTicksRemaining, before - 10);
    expect(after.plotStates[plots.first]!.compostItems, hasLength(5));
  });

  test('a full plot takes no more of the same compost', () {
    final state = farmer(List.filled(5, compost));
    expect(state.compostNeeded(plots.first, compost), 0);
    expect(state.compostPlot(plots.first, compost), same(state));
  });

  test('a part-composted plot is topped up', () {
    final state = farmer(List.filled(2, compost));
    final after = state.compostPlot(plots.first, compost);
    expect(used(state, after, compost), 3);
    expect(after.plotStates[plots.first]!.compostApplied, 50);
  });

  test('Weird Gloop replaces plain compost for its harvest bonus', () {
    final state = farmer(List.filled(5, compost));
    final after = state.compostPlot(plots.first, gloop);
    expect(used(state, after, gloop), 1);
    expect(after.plotStates[plots.first]!.compostItems, [gloop]);
    expect(
      state.plotWithCompost(plots.first, gloop).compostItems,
      after.plotStates[plots.first]!.compostItems,
    );
  });

  test('plain compost does not replace Weird Gloop', () {
    final state = farmer([gloop]);
    expect(state.compostNeeded(plots.first, compost), 0);
    expect(state.compostPlot(plots.first, compost), same(state));
    expect(state.plotWithCompost(plots.first, compost).compostItems, [gloop]);
  });

  test('composting with too little uses what there is', () {
    final state = farmer(const [], composts: 3);
    final after = state.compostPlot(plots.first, compost);
    expect(after.plotStates[plots.first]!.compostApplied, 30);
  });

  test('Plant All composts only the plots that need it', () {
    final state = farmer(List.filled(5, compost));
    final after = state.plantAllCrops(
      crop.categoryId,
      crop,
      compost,
      Random(0),
    )!;
    expect(used(state, after, compost), 5);
    for (final plot in plots) {
      expect(after.plotStates[plot]!.isGrowing, isTrue);
      expect(after.plotStates[plot]!.compostApplied, 50);
    }
  });

  test('Plant All wastes no compost on a plot it has no seeds for', () {
    final full = farmer(const []);
    final state = full.copyWith(
      inventory: Inventory.fromItems(testItems, [
        ItemStack(seed, count: full.cropSeedCost(crop)),
        ItemStack(compost, count: 20),
      ]),
    );
    final after = state.plantAllCrops(
      crop.categoryId,
      crop,
      compost,
      Random(0),
    )!;
    expect(used(state, after, compost), 5);
  });
}
