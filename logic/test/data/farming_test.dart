import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  group('Farming countdown pattern', () {
    test('PlotState uses countdown pattern like mining/stunned', () {
      // Verify that PlotState uses the countdown pattern (growthTicksRemaining)
      // instead of timestamp-based tracking (plantedAtTick).

      final cropId = ActionId.test(Skill.farming, 'Potato');

      // Create a plot with 100 ticks remaining
      final plot = PlotState(cropId: cropId, growthTicksRemaining: 100);

      expect(plot.growthTicksRemaining, 100);
      expect(plot.isGrowing, true);
      expect(plot.isReadyToHarvest, false);

      // Decrement the countdown
      final updated = plot.copyWith(growthTicksRemaining: 50);
      expect(updated.growthTicksRemaining, 50);
      expect(updated.isGrowing, true);

      // Reach zero
      final ready = plot.copyWith(growthTicksRemaining: 0);
      expect(ready.growthTicksRemaining, 0);
      expect(ready.isGrowing, false);
      expect(ready.isReadyToHarvest, true);
    });

    test('PlotState handles null cropId (empty plot)', () {
      const emptyPlot = PlotState.empty();

      expect(emptyPlot.cropId, isNull);
      expect(emptyPlot.isEmpty, true);
      expect(emptyPlot.isGrowing, false);
      expect(emptyPlot.isReadyToHarvest, false);
    });

    test('PlotState serialization preserves countdown', () {
      final cropId = ActionId.test(Skill.farming, 'Potato');
      final plot = PlotState(cropId: cropId, growthTicksRemaining: 42);

      final json = plot.toJson();
      final restored = PlotState.fromJson(testItems, json);

      expect(restored.cropId, cropId);
      expect(restored.growthTicksRemaining, 42);
      expect(restored.isGrowing, true);
    });

    test('PlotState ready state (countdown at 0)', () {
      final cropId = ActionId.test(Skill.farming, 'Carrot');
      final readyPlot = PlotState(cropId: cropId, growthTicksRemaining: 0);

      expect(readyPlot.isGrowing, false);
      expect(readyPlot.isReadyToHarvest, true);
    });

    test('PlotState ready state (countdown null)', () {
      final cropId = ActionId.test(Skill.farming, 'Carrot');
      final readyPlot = PlotState(cropId: cropId);

      expect(readyPlot.isGrowing, false);
      expect(readyPlot.isReadyToHarvest, true);
    });
  });

  group('Farming crop baseQuantity', () {
    Map<String, dynamic> cropJson({int? baseQuantity}) => {
      'id': 'Test_Crop',
      'categoryID': 'melvorD:Allotment',
      'level': 1,
      'baseExperience': 8,
      'baseInterval': 30000,
      'productId': 'melvorD:Potato',
      'seedCost': {'id': 'melvorD:Potato_Seed', 'quantity': 3},
      'baseQuantity': ?baseQuantity,
    };

    test('defaults to 5 as FarmingRecipe does in farming2.js', () {
      final crop = FarmingCrop.fromJson(
        cropJson(),
        namespace: 'melvorD',
        productName: (id) => id.name,
      );
      expect(crop.baseQuantity, 5);
    });

    test('uses the data value when present', () {
      final crop = FarmingCrop.fromJson(
        cropJson(baseQuantity: 2),
        namespace: 'melvorD',
        productName: (id) => id.name,
      );
      expect(crop.baseQuantity, 2);
    });
  });

  test('crops are named for the tree that grows, or what they give', () {
    String name(String id) => testRegistries.farming.crops
        .firstWhere((c) => c.id.localId == MelvorId(id))
        .name;
    expect(name('melvorD:Snape_Grass'), 'Snape Grass');
    expect(name('melvorD:Garum_Herb'), 'Garum Herb');
    expect(name('melvorD:Oak_Logs'), 'Oak Tree');
    expect(name('melvorF:Apple'), 'Apple Tree');
  });

  group('Farming XP', () {
    // Per the spec:
    // - Planting allotment/herb seeds grants base XP
    // - Planting tree seeds grants NO XP
    // - Harvesting trees grants fixed XP (baseXP)
    // - Harvesting allotments/herbs grants XP = baseXP * quantity harvested

    late FarmingCrop allotmentCrop;
    late FarmingCrop treeCrop;
    late FarmingCategory allotmentCategory;
    late FarmingCategory treeCategory;
    late MelvorId plotId;

    setUpAll(() {
      // Get an allotment crop (level 1 for easier testing)
      allotmentCategory = testRegistries.farmingCategories.firstWhere(
        (c) => c.name == 'Allotments',
      );
      allotmentCrop = testRegistries.farming
          .cropsForCategory(allotmentCategory.id)
          .firstWhere((c) => c.unlockLevel == 1);

      // Get a tree crop (trees start at level 15, so get the lowest level one)
      treeCategory = testRegistries.farmingCategories.firstWhere(
        (c) => c.name == 'Trees',
      );
      final treeCrops = testRegistries.farming.cropsForCategory(treeCategory.id)
        ..sort((a, b) => a.unlockLevel.compareTo(b.unlockLevel));
      treeCrop = treeCrops.first;

      // Get an unlocked plot
      plotId = testRegistries.farming.initialPlots().first;
    });

    test('allotment category has correct flags', () {
      expect(allotmentCategory.giveXPOnPlant, isTrue);
      expect(allotmentCategory.scaleXPWithQuantity, isTrue);
    });

    test('tree category has correct flags', () {
      expect(treeCategory.giveXPOnPlant, isFalse);
      expect(treeCategory.scaleXPWithQuantity, isFalse);
    });

    test('planting allotment seed grants base XP', () {
      final seed = testRegistries.items.byId(allotmentCrop.seedId);
      var state = GlobalState.empty(testRegistries);
      state = state.copyWith(
        inventory: Inventory.fromItems(testItems, [
          ItemStack(seed, count: allotmentCrop.seedCost),
        ]),
      );

      final xpBefore = state.skillState(Skill.farming).xp;
      state = state.plantCrop(plotId, allotmentCrop, Random(0));
      final xpAfter = state.skillState(Skill.farming).xp;

      expect(xpAfter - xpBefore, allotmentCrop.xp);
    });

    test('planting tree seed grants NO XP', () {
      final seed = testRegistries.items.byId(treeCrop.seedId);
      var state = GlobalState.empty(testRegistries);
      // Set farming level high enough for the tree crop
      state = state.copyWith(
        inventory: Inventory.fromItems(testItems, [
          ItemStack(seed, count: treeCrop.seedCost),
        ]),
        skillStates: {
          Skill.farming: SkillState(
            xp: startXpForLevel(treeCrop.unlockLevel),
            masteryPoolXp: 0,
          ),
        },
      );

      final xpBefore = state.skillState(Skill.farming).xp;
      state = state.plantCrop(plotId, treeCrop, Random(0));
      final xpAfter = state.skillState(Skill.farming).xp;

      expect(xpAfter - xpBefore, 0);
    });

    test('planting a crop above the player farming level throws', () {
      // treeCrop unlocks above level 1, and GlobalState.empty starts at 1.
      expect(treeCrop.unlockLevel, greaterThan(1));

      final seed = testRegistries.items.byId(treeCrop.seedId);
      final state = GlobalState.empty(testRegistries).copyWith(
        inventory: Inventory.fromItems(testItems, [
          ItemStack(seed, count: treeCrop.seedCost),
        ]),
      );

      expect(
        () => state.plantCrop(plotId, treeCrop, Random(0)),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            allOf(
              contains(treeCrop.name),
              contains('level ${treeCrop.unlockLevel}'),
            ),
          ),
        ),
      );
    });

    test('harvesting tree grants fixed XP (not scaled by quantity)', () {
      final random = Random(42);
      final seed = testRegistries.items.byId(treeCrop.seedId);
      var state = GlobalState.empty(testRegistries);
      // Set farming level high enough for the tree crop
      state = state.copyWith(
        inventory: Inventory.fromItems(testItems, [
          ItemStack(seed, count: treeCrop.seedCost),
        ]),
        skillStates: {
          Skill.farming: SkillState(
            xp: startXpForLevel(treeCrop.unlockLevel),
            masteryPoolXp: 0,
          ),
        },
      );

      // Plant and immediately set as ready
      state = state.plantCrop(plotId, treeCrop, Random(0));
      final readyPlotState = PlotState(
        cropId: treeCrop.id,
        growthTicksRemaining: 0,
      );
      state = state.copyWith(plotStates: {plotId: readyPlotState});

      final xpBefore = state.skillState(Skill.farming).xp;
      (state, _) = state.harvestCrop(plotId, random);
      final xpAfter = state.skillState(Skill.farming).xp;

      // Tree harvest should give exactly baseXP (not scaled)
      expect(xpAfter - xpBefore, treeCrop.xp);
    });

    test('harvesting allotment grants XP scaled by quantity', () {
      final random = Random(42);
      final seed = testRegistries.items.byId(allotmentCrop.seedId);
      final product = testRegistries.items.byId(allotmentCrop.productId);
      var state = GlobalState.empty(testRegistries);
      state = state.copyWith(
        inventory: Inventory.fromItems(testItems, [
          ItemStack(seed, count: allotmentCrop.seedCost),
        ]),
      );

      // Plant (grants base XP)
      state = state.plantCrop(plotId, allotmentCrop, Random(0));

      // Set as ready to harvest
      final readyPlotState = PlotState(
        cropId: allotmentCrop.id,
        growthTicksRemaining: 0,
      );
      state = state.copyWith(plotStates: {plotId: readyPlotState});

      final xpBeforeHarvest = state.skillState(Skill.farming).xp;
      (state, _) = state.harvestCrop(plotId, random);
      final xpAfterHarvest = state.skillState(Skill.farming).xp;

      // Determine how many items were harvested
      final harvestedQuantity = state.inventory.countOfItem(product);

      // Allotment harvest should give baseXP * quantity
      final expectedHarvestXp = allotmentCrop.xp * harvestedQuantity;
      expect(xpAfterHarvest - xpBeforeHarvest, expectedHarvestXp);
    });
  });

  group('Harvest success chance', () {
    late FarmingCrop allotmentCrop;
    late MelvorId plotId;

    setUpAll(() {
      final allotmentCategory = testRegistries.farmingCategories.firstWhere(
        (c) => c.name == 'Allotments',
      );
      allotmentCrop = testRegistries.farming
          .cropsForCategory(allotmentCategory.id)
          .firstWhere((c) => c.unlockLevel == 1);
      plotId = testRegistries.farming.initialPlots().first;
    });

    test('harvest fails ~50% of the time with no compost', () {
      // Use fixed seed random to get predictable results
      // We'll test many harvests to verify the success rate is around 50%
      var successCount = 0;
      const trials = 100;

      for (var i = 0; i < trials; i++) {
        final random = Random(i); // Different seed each iteration
        final seed = testRegistries.items.byId(allotmentCrop.seedId);
        var state = GlobalState.empty(testRegistries);
        state = state.copyWith(
          inventory: Inventory.fromItems(testItems, [
            ItemStack(seed, count: allotmentCrop.seedCost),
          ]),
        );

        // Plant the crop
        state = state.plantCrop(plotId, allotmentCrop, Random(0));

        // One tick from grown (no compost = 50% growth chance); the crop
        // lives or dies as it finishes (Farming.growPlots).
        final growingPlotState = PlotState(
          cropId: allotmentCrop.id,
          growthTicksRemaining: 1,
        );
        state = state.copyWith(plotStates: {plotId: growingPlotState});
        final builder = StateUpdateBuilder(state);
        consumeTicks(builder, 1, random: random);
        state = builder.build();

        final product = testRegistries.items.byId(allotmentCrop.productId);
        (state, _) = state.harvestCrop(plotId, random);

        if (state.inventory.countOfItem(product) > 0) {
          successCount++;
        }
      }

      // With 50% success rate and 100 trials, we expect roughly 50 successes
      // Allow some variance (40-60 range)
      expect(successCount, greaterThan(30));
      expect(successCount, lessThan(70));
    });

    test('harvest succeeds with 50 compost (100% success chance)', () {
      // With 50 compost, success chance is 50% + 50% = 100%
      final random = Random(42);
      final seed = testRegistries.items.byId(allotmentCrop.seedId);
      var state = GlobalState.empty(testRegistries);
      state = state.copyWith(
        inventory: Inventory.fromItems(testItems, [
          ItemStack(seed, count: allotmentCrop.seedCost),
        ]),
      );

      // Plant the crop
      state = state.plantCrop(plotId, allotmentCrop, Random(0));

      // Set as ready to harvest with 50 compost = 100% success
      final compost50 = testCompost(compostValue: 50);
      final readyPlotState = PlotState(
        cropId: allotmentCrop.id,
        growthTicksRemaining: 0,
        compostItems: [compost50],
      );
      state = state.copyWith(plotStates: {plotId: readyPlotState});

      final product = testRegistries.items.byId(allotmentCrop.productId);
      (state, _) = state.harvestCrop(plotId, random);

      // With 100% success, we should always get the product
      expect(state.inventory.countOfItem(product), greaterThan(0));
    });

    test('a dead crop is cleared for nothing', () {
      final seed = testRegistries.items.byId(allotmentCrop.seedId);
      var state = GlobalState.empty(testRegistries).copyWith(
        inventory: Inventory.fromItems(testItems, [
          ItemStack(seed, count: allotmentCrop.seedCost),
        ]),
      );
      state = state.plantCrop(plotId, allotmentCrop, Random(0));
      state = state.copyWith(
        plotStates: {
          plotId: PlotState(
            cropId: allotmentCrop.id,
            growthTicksRemaining: 0,
            isDead: true,
          ),
        },
      );

      final product = testRegistries.items.byId(allotmentCrop.productId);
      (state, _) = state.harvestCrop(plotId, Random(0));

      expect(state.inventory.countOfItem(product), 0);
      expect(state.plotStates[plotId], isNull);
    });

    test('a dead plot survives a save', () {
      final dead = PlotState(
        cropId: allotmentCrop.id,
        growthTicksRemaining: 0,
        isDead: true,
      );
      final restored = PlotState.fromJson(testItems, dead.toJson());
      expect(restored.isDead, isTrue);
      expect(restored.isReadyToHarvest, isTrue);
      expect(
        PlotState.fromJson(testItems, const PlotState().toJson()).isDead,
        isFalse,
      );
    });
  });

  group('Harvest bonus', () {
    late FarmingCrop allotmentCrop;
    late FarmingCategory allotmentCategory;
    late MelvorId plotId;

    setUpAll(() {
      allotmentCategory = testRegistries.farmingCategories.firstWhere(
        (c) => c.name == 'Allotments',
      );
      allotmentCrop = testRegistries.farming
          .cropsForCategory(allotmentCategory.id)
          .firstWhere((c) => c.unlockLevel == 1);
      plotId = testRegistries.farming.initialPlots().first;
    });

    test('harvest bonus increases quantity by percentage', () {
      final seed = testRegistries.items.byId(allotmentCrop.seedId);

      // First harvest without harvest bonus
      var stateWithout = GlobalState.empty(testRegistries);
      stateWithout = stateWithout.copyWith(
        inventory: Inventory.fromItems(testItems, [
          ItemStack(seed, count: allotmentCrop.seedCost),
        ]),
      );
      stateWithout = stateWithout.plantCrop(plotId, allotmentCrop, Random(0));
      // Compost with 50 value (100% success), no harvest bonus
      final compostNoBonus = testCompost(compostValue: 50);
      final plotStateWithout = PlotState(
        cropId: allotmentCrop.id,
        growthTicksRemaining: 0,
        compostItems: [compostNoBonus],
      );
      stateWithout = stateWithout.copyWith(
        plotStates: {plotId: plotStateWithout},
      );

      final product = testRegistries.items.byId(allotmentCrop.productId);
      (stateWithout, _) = stateWithout.harvestCrop(plotId, Random(42));
      final quantityWithout = stateWithout.inventory.countOfItem(product);

      // Now harvest with 50% harvest bonus (large enough to see the difference)
      var stateWith = GlobalState.empty(testRegistries);
      stateWith = stateWith.copyWith(
        inventory: Inventory.fromItems(testItems, [
          ItemStack(seed, count: allotmentCrop.seedCost),
        ]),
      );
      stateWith = stateWith.plantCrop(plotId, allotmentCrop, Random(0));
      // Compost with 50 value (100% success) and 50% harvest bonus
      final compostWithBonus = testCompost(compostValue: 50, harvestBonus: 50);
      final plotStateWith = PlotState(
        cropId: allotmentCrop.id,
        growthTicksRemaining: 0,
        compostItems: [compostWithBonus],
      );
      stateWith = stateWith.copyWith(plotStates: {plotId: plotStateWith});

      (stateWith, _) = stateWith.harvestCrop(plotId, Random(42));
      final quantityWith = stateWith.inventory.countOfItem(product);

      // Skill.modifyPrimaryProductQuantity: mastery level 1 adds 0.4 to the
      // base quantity, compost raises it by a percentage, it is floored, then
      // Farming's harvest multiplier applies.
      // Without bonus: floor(5.4) * 2 = 10. With +50%: floor(8.1) * 2 = 16.
      final baseQuantity = allotmentCrop.baseQuantity + 0.4;
      final multiplier = allotmentCategory.harvestMultiplier;
      final expectedWithout = baseQuantity.floor() * multiplier;
      final expectedWith = (baseQuantity * 1.5).floor() * multiplier;

      expect(quantityWithout, expectedWithout);
      expect(quantityWith, expectedWith);
      expect(quantityWith, greaterThan(quantityWithout));
    });

    test('applyCompost stores harvestBonus from item', () {
      // Create a test item with compostValue=50 and harvestBonus=10
      final weirdGloop = Item.test(
        'Weird Gloop',
        gp: 750,
        compostValue: 50,
        harvestBonus: 10,
      );

      final seed = testRegistries.items.byId(allotmentCrop.seedId);
      var state = GlobalState.empty(testRegistries);
      state = state.copyWith(
        inventory: Inventory.fromItems(testItems, [
          ItemStack(seed, count: allotmentCrop.seedCost),
          ItemStack(weirdGloop, count: 1),
        ]),
      );

      // Apply the item to the plot
      state = state.applyCompost(plotId, weirdGloop);

      // Verify both compost and harvest bonus were stored
      final plotState = state.plotStates[plotId]!;
      expect(plotState.compostApplied, 50);
      expect(plotState.harvestBonusApplied, 10);
    });
  });

  group('Clear plot', () {
    late FarmingCrop allotmentCrop;
    late MelvorId plotId;

    setUpAll(() {
      final allotmentCategory = testRegistries.farmingCategories.firstWhere(
        (c) => c.name == 'Allotments',
      );
      allotmentCrop = testRegistries.farming
          .cropsForCategory(allotmentCategory.id)
          .firstWhere((c) => c.unlockLevel == 1);
      plotId = testRegistries.farming.initialPlots().first;
    });

    test('clearPlot clears both seeds and compost', () {
      final seed = testRegistries.items.byId(allotmentCrop.seedId);
      var state = GlobalState.empty(testRegistries);

      state = state.copyWith(
        inventory: Inventory.fromItems(testItems, [
          ItemStack(seed, count: allotmentCrop.seedCost),
        ]),
      );

      // Plant the crop
      state = state.plantCrop(plotId, allotmentCrop, Random(0));

      // Manually set up plot with compost (as if compost was applied)
      final compost = testCompost(compostValue: 25, harvestBonus: 5);
      final plotWithCompost = PlotState(
        cropId: allotmentCrop.id,
        growthTicksRemaining: 100,
        compostItems: [compost],
      );
      state = state.copyWith(plotStates: {plotId: plotWithCompost});

      // Verify the plot has both the crop and the compost
      expect(state.plotStates[plotId]!.cropId, allotmentCrop.id);
      expect(state.plotStates[plotId]!.compostApplied, 25);
      expect(state.plotStates[plotId]!.harvestBonusApplied, 5);
      expect(state.plotStates[plotId]!.isGrowing, isTrue);

      // Clear the plot
      state = state.clearPlot(plotId);

      // Verify the plot is completely cleared (no entry in plotStates)
      expect(state.plotStates[plotId], isNull);
    });

    test('clearPlot clears plot with only compost applied', () {
      var state = GlobalState.empty(testRegistries);

      // Create a compost item
      final compost = Item.test(
        'Test Compost',
        gp: 100,
        compostValue: 30,
        harvestBonus: 10,
      );

      state = state.copyWith(
        inventory: Inventory.fromItems(testItems, [
          ItemStack(compost, count: 1),
        ]),
      );

      // Apply compost to empty plot (no seed planted)
      state = state.applyCompost(plotId, compost);

      // Verify compost was applied
      expect(state.plotStates[plotId]!.compostApplied, 30);
      expect(state.plotStates[plotId]!.isEmpty, isTrue); // No crop planted

      // Clear the plot
      state = state.clearPlot(plotId);

      // Verify the plot is completely cleared
      expect(state.plotStates[plotId], isNull);
    });
  });

  group('harvestAllCrops', () {
    late FarmingCrop allotmentCrop;
    late FarmingCategory allotmentCategory;
    late List<FarmingPlot> allotmentPlots;

    setUpAll(() {
      allotmentCategory = testRegistries.farmingCategories.firstWhere(
        (c) => c.name == 'Allotments',
      );
      allotmentCrop = testRegistries.farming
          .cropsForCategory(allotmentCategory.id)
          .firstWhere((c) => c.unlockLevel == 1);
      // Use all allotment plots (we'll manually unlock them in tests)
      allotmentPlots = testRegistries.farming.plotsForCategory(
        allotmentCategory.id,
      );
    });

    /// Creates a state with all allotment plots unlocked.
    GlobalState stateWithUnlockedPlots({int gp = 5000}) {
      final base = GlobalState.empty(testRegistries);
      return base.copyWith(
        currencies: {Currency.gp: gp},
        unlockedPlots: {
          ...base.unlockedPlots,
          ...{for (final p in allotmentPlots) p.id},
        },
      );
    }

    test('harvests all ready plots and deducts GP', () {
      final random = Random(42);
      final plotId1 = allotmentPlots[0].id;
      final plotId2 = allotmentPlots[1].id;

      var state = stateWithUnlockedPlots();
      state = state.copyWith(
        plotStates: {
          plotId1: PlotState(
            cropId: allotmentCrop.id,
            growthTicksRemaining: 0,
            compostItems: [testCompost(compostValue: 50)],
          ),
          plotId2: PlotState(
            cropId: allotmentCrop.id,
            growthTicksRemaining: 0,
            compostItems: [testCompost(compostValue: 50)],
          ),
        },
      );

      final result = state.harvestAllCrops(allotmentCategory.id, random);
      expect(result, isNotNull);

      final (newState, changes) = result!;
      // GP deducted
      expect(newState.gp, 3000);
      // Both plots cleared
      expect(newState.plotStates[plotId1], isNull);
      expect(newState.plotStates[plotId2], isNull);
      // Got products
      final product = testRegistries.items.byId(allotmentCrop.productId);
      expect(newState.inventory.countOfItem(product), greaterThan(0));
      // Changes are not empty
      expect(changes.isEmpty, isFalse);
    });

    test('returns null when cannot afford GP', () {
      final random = Random(42);
      final plotId = allotmentPlots[0].id;

      var state = stateWithUnlockedPlots(gp: 1999);
      state = state.copyWith(
        plotStates: {
          plotId: PlotState(cropId: allotmentCrop.id, growthTicksRemaining: 0),
        },
      );

      final result = state.harvestAllCrops(allotmentCategory.id, random);
      expect(result, isNull);
    });

    test('returns null when no plots are ready', () {
      final random = Random(42);
      final plotId = allotmentPlots[0].id;

      var state = stateWithUnlockedPlots();
      state = state.copyWith(
        plotStates: {
          // Growing, not ready
          plotId: PlotState(
            cropId: allotmentCrop.id,
            growthTicksRemaining: 100,
          ),
        },
      );

      final result = state.harvestAllCrops(allotmentCategory.id, random);
      expect(result, isNull);
    });

    test('only harvests plots in the specified category', () {
      final random = Random(42);
      final allotmentPlotId = allotmentPlots[0].id;

      // Get a tree category plot
      final treeCategory = testRegistries.farmingCategories.firstWhere(
        (c) => c.name == 'Trees',
      );
      final treePlots = testRegistries.farming.plotsForCategory(
        treeCategory.id,
      );
      final treePlotId = treePlots.first.id;

      final treeCrops = testRegistries.farming.cropsForCategory(treeCategory.id)
        ..sort((a, b) => a.unlockLevel.compareTo(b.unlockLevel));
      final treeCrop = treeCrops.first;

      var state = stateWithUnlockedPlots();
      state = state.copyWith(
        unlockedPlots: {...state.unlockedPlots, treePlotId},
        plotStates: {
          allotmentPlotId: PlotState(
            cropId: allotmentCrop.id,
            growthTicksRemaining: 0,
            compostItems: [testCompost(compostValue: 50)],
          ),
          treePlotId: PlotState(
            cropId: treeCrop.id,
            growthTicksRemaining: 0,
            compostItems: [testCompost(compostValue: 50)],
          ),
        },
      );

      // Harvest only allotments
      final result = state.harvestAllCrops(allotmentCategory.id, random);
      expect(result, isNotNull);

      final (newState, _) = result!;
      // Allotment plot cleared
      expect(newState.plotStates[allotmentPlotId], isNull);
      // Tree plot still ready
      expect(newState.plotStates[treePlotId]?.isReadyToHarvest, isTrue);
    });

    group('harvestAndReplantCrops', () {
      /// Two ready allotments and [seedPlantings] plantings' worth of seeds.
      GlobalState readyWithSeeds({required int seedPlantings, int gp = 7000}) {
        final state = stateWithUnlockedPlots(gp: gp);
        final seed = testRegistries.items.byId(allotmentCrop.seedId);
        return state.copyWith(
          inventory: Inventory.fromItems(testRegistries.items, [
            if (seedPlantings > 0)
              ItemStack(
                seed,
                count: state.cropSeedCost(allotmentCrop) * seedPlantings,
              ),
          ]),
          plotStates: {
            for (final plot in allotmentPlots.take(2))
              plot.id: PlotState(
                cropId: allotmentCrop.id,
                growthTicksRemaining: 0,
              ),
          },
        );
      }

      test('harvests, replants the same crop and charges both fees', () {
        final (state, changes) = readyWithSeeds(
          seedPlantings: 2,
        ).harvestAndReplantCrops(allotmentCategory.id, Random(42))!;
        expect(state.gp, 0);
        for (final plot in allotmentPlots.take(2)) {
          final plotState = state.plotStates[plot.id]!;
          expect(plotState.cropId, allotmentCrop.id);
          expect(plotState.isGrowing, isTrue);
        }
        final product = testRegistries.items.byId(allotmentCrop.productId);
        expect(state.inventory.countOfItem(product), greaterThan(0));
        expect(changes.isEmpty, isFalse);
      });

      test('puts back the compost each plot held, for its fee', () {
        final compost = testRegistries.items.byName('Compost');
        final [first, second, ...] = allotmentPlots;
        GlobalState composted({required int held}) {
          final state = readyWithSeeds(seedPlantings: 2, gp: 9000);
          return state.copyWith(
            inventory: state.inventory.adding(ItemStack(compost, count: held)),
            plotStates: {
              ...state.plotStates,
              first.id: state.plotStates[first.id]!.copyWith(
                compostItems: List.filled(3, compost),
              ),
            },
          );
        }

        expect(composted(held: 3).replantCompost(allotmentCategory.id), {
          compost: 3,
        });
        final (state, _) = composted(
          held: 4,
        ).harvestAndReplantCrops(allotmentCategory.id, Random(42))!;
        expect(state.gp, 0);
        expect(state.inventory.countOfItem(compost), 1);
        expect(state.plotStates[first.id]!.compostItems, hasLength(3));
        expect(state.plotStates[second.id]!.compostItems, isEmpty);

        expect(
          composted(
            held: 2,
          ).harvestAndReplantCrops(allotmentCategory.id, Random(42)),
          isNull,
        );
      });

      test('leaves plots empty when seeds run out', () {
        final (state, _) = readyWithSeeds(
          seedPlantings: 1,
        ).harvestAndReplantCrops(allotmentCategory.id, Random(42))!;
        final planted = allotmentPlots
            .take(2)
            .where((p) => state.plotStates[p.id]?.isGrowing ?? false);
        expect(planted, hasLength(1));
      });

      test('charges only Harvest All when nothing is replanted', () {
        final (state, _) = readyWithSeeds(
          seedPlantings: 0,
        ).harvestAndReplantCrops(allotmentCategory.id, Random(42))!;
        expect(state.gp, 7000 - GlobalState.harvestAllGpCost);
      });

      test('returns null when Harvest All would', () {
        expect(
          readyWithSeeds(
            seedPlantings: 2,
            gp: 1999,
          ).harvestAndReplantCrops(allotmentCategory.id, Random(42)),
          isNull,
        );
      });
    });
  });

  group('plantAllCrops', () {
    late FarmingCrop allotmentCrop;
    late FarmingCategory allotmentCategory;
    late List<FarmingPlot> allotmentPlots;

    setUpAll(() {
      allotmentCategory = testRegistries.farmingCategories.firstWhere(
        (c) => c.name == 'Allotments',
      );
      allotmentCrop = testRegistries.farming
          .cropsForCategory(allotmentCategory.id)
          .firstWhere((c) => c.unlockLevel == 1);
      allotmentPlots = testRegistries.farming.plotsForCategory(
        allotmentCategory.id,
      );
    });

    /// Creates a state with all allotment plots unlocked.
    GlobalState stateWithUnlockedPlots({int gp = 10000}) {
      final base = GlobalState.empty(testRegistries);
      return base.copyWith(
        currencies: {Currency.gp: gp},
        unlockedPlots: {
          ...base.unlockedPlots,
          ...{for (final p in allotmentPlots) p.id},
        },
      );
    }

    test('plants in all empty plots and deducts GP', () {
      final seed = testRegistries.items.byId(allotmentCrop.seedId);

      var state = stateWithUnlockedPlots();
      state = state.copyWith(
        inventory: Inventory.fromItems(testItems, [
          ItemStack(seed, count: allotmentCrop.seedCost * 20),
        ]),
      );

      final result = state.plantAllCrops(
        allotmentCategory.id,
        allotmentCrop,
        null,
        Random(0),
      );
      expect(result, isNotNull);

      final newState = result!;
      // GP deducted (5000 base, no compost)
      expect(newState.gp, 5000);

      // All allotment plots should have crops
      for (final plot in allotmentPlots) {
        final ps = newState.plotStates[plot.id];
        expect(ps, isNotNull, reason: 'Plot ${plot.id} should have a crop');
        expect(ps!.isGrowing, isTrue);
        expect(ps.cropId, allotmentCrop.id);
      }
    });

    test('returns null when cannot afford GP', () {
      final seed = testRegistries.items.byId(allotmentCrop.seedId);

      var state = stateWithUnlockedPlots(gp: 4999);
      state = state.copyWith(
        inventory: Inventory.fromItems(testItems, [
          ItemStack(seed, count: allotmentCrop.seedCost * 10),
        ]),
      );

      final result = state.plantAllCrops(
        allotmentCategory.id,
        allotmentCrop,
        null,
        Random(0),
      );
      expect(result, isNull);
    });

    test('returns null when no empty plots', () {
      var state = stateWithUnlockedPlots();
      state = state.copyWith(
        plotStates: {
          // Fill all plots with growing crops
          for (final plot in allotmentPlots)
            plot.id: PlotState(
              cropId: allotmentCrop.id,
              growthTicksRemaining: 100,
            ),
        },
      );

      final result = state.plantAllCrops(
        allotmentCategory.id,
        allotmentCrop,
        null,
        Random(0),
      );
      expect(result, isNull);
    });

    test('stops planting when seeds run out', () {
      final seed = testRegistries.items.byId(allotmentCrop.seedId);

      // Only enough seeds for 1 plot
      var state = stateWithUnlockedPlots();
      state = state.copyWith(
        inventory: Inventory.fromItems(testItems, [
          ItemStack(seed, count: allotmentCrop.seedCost),
        ]),
      );

      final result = state.plantAllCrops(
        allotmentCategory.id,
        allotmentCrop,
        null,
        Random(0),
      );
      expect(result, isNotNull);

      final newState = result!;
      // Only one plot should be planted
      final plantedCount = allotmentPlots.where((plot) {
        final ps = newState.plotStates[plot.id];
        return ps != null && ps.isGrowing;
      }).length;
      expect(plantedCount, 1);
    });

    test('plants with compost and deducts extra GP', () {
      final seed = testRegistries.items.byId(allotmentCrop.seedId);
      final compost = Item.test('Compost', gp: 50, compostValue: 10);

      var state = stateWithUnlockedPlots();
      state = state.copyWith(
        inventory: Inventory.fromItems(testItems, [
          ItemStack(seed, count: allotmentCrop.seedCost * 20),
          ItemStack(compost, count: 100),
        ]),
      );

      final result = state.plantAllCrops(
        allotmentCategory.id,
        allotmentCrop,
        compost,
        Random(0),
      );
      expect(result, isNotNull);

      final newState = result!;
      // GP deducted (5000 + 2000 for compost = 7000)
      expect(newState.gp, 10000 - 7000);

      // All initial allotment plots should have crops with compost
      for (final plot in allotmentPlots) {
        final ps = newState.plotStates[plot.id];
        expect(ps, isNotNull);
        expect(ps!.isGrowing, isTrue);
        expect(ps.compostApplied, 50); // 5 x 10
      }
    });

    test('skips compost when it runs out but still plants', () {
      final seed = testRegistries.items.byId(allotmentCrop.seedId);
      final compost = Item.test('Compost', gp: 50, compostValue: 10);

      // Only enough compost for 1 plot (5 per plot)
      var state = stateWithUnlockedPlots();
      state = state.copyWith(
        inventory: Inventory.fromItems(testItems, [
          ItemStack(seed, count: allotmentCrop.seedCost * 20),
          ItemStack(compost, count: 5),
        ]),
      );

      final result = state.plantAllCrops(
        allotmentCategory.id,
        allotmentCrop,
        compost,
        Random(0),
      );
      expect(result, isNotNull);

      final newState = result!;
      // Count plots with and without compost
      var withCompost = 0;
      var withoutCompost = 0;
      for (final plot in allotmentPlots) {
        final ps = newState.plotStates[plot.id];
        if (ps != null && ps.isGrowing) {
          if (ps.compostApplied > 0) {
            withCompost++;
          } else {
            withoutCompost++;
          }
        }
      }
      expect(withCompost, 1);
      expect(withoutCompost, greaterThan(0));
    });
  });

  group('Farming mastery', () {
    late FarmingCrop allotmentCrop;
    late FarmingCrop treeCrop;
    late MelvorId allotmentPlotId;

    setUpAll(() {
      final allotmentCategory = testRegistries.farmingCategories.firstWhere(
        (c) => c.name == 'Allotments',
      );
      final treeCategory = testRegistries.farmingCategories.firstWhere(
        (c) => c.name == 'Trees',
      );
      allotmentCrop = testRegistries.farming
          .cropsForCategory(allotmentCategory.id)
          .firstWhere((c) => c.unlockLevel == 1);
      treeCrop = testRegistries.farming
          .cropsForCategory(treeCategory.id)
          .reduce((a, b) => a.unlockLevel <= b.unlockLevel ? a : b);
      allotmentPlotId = testRegistries.farming.initialPlots().first;
    });

    test('crops track mastery but are never the active action', () {
      expect(
        testRegistries.masteryActionsForSkill(Skill.farming),
        isNotEmpty,
        reason: 'crops must count toward farming mastery',
      );
      expect(
        testRegistries.actionsForSkill(Skill.farming),
        isEmpty,
        reason: 'crops must not be offered as an activity to switch to',
      );
      expect(
        () => GlobalState.test(
          testRegistries,
        ).startAction(allotmentCrop, random: Random(0)),
        throwsException,
        reason: 'a crop is not performable, so it cannot be started',
      );
    });

    test('farming has a non-zero mastery pool capacity', () {
      // Before crops were registered as mastery actions this was 0, which
      // made the mastery pool bar and its checkpoint bonuses unreachable.
      expect(maxMasteryPoolXpForSkill(testRegistries, Skill.farming), 12000000);
    });

    test('mastery XP does not depend on the crop category', () {
      // masteryXPDivider normalizes growth interval, so an allotment and a
      // tree at the same mastery level earn the same mastery XP per harvest,
      // even though the tree grants vastly more skill XP.
      final state = GlobalState.empty(testRegistries);
      expect(
        state.masteryXpPerAction(allotmentCrop),
        state.masteryXpPerAction(treeCrop),
      );
      expect(treeCrop.xp, greaterThan(allotmentCrop.xp));
    });

    test('successful harvest awards action mastery XP and pool XP', () {
      final seed = testItems.byId(allotmentCrop.seedId);
      var state = GlobalState.empty(testRegistries).copyWith(
        inventory: Inventory.fromItems(testItems, [
          ItemStack(seed, count: allotmentCrop.seedCost),
        ]),
      );
      state = state.plantCrop(allotmentPlotId, allotmentCrop, Random(0));
      state = state.copyWith(
        plotStates: {
          allotmentPlotId: PlotState(
            cropId: allotmentCrop.id,
            growthTicksRemaining: 0,
          ),
        },
      );

      // Seed 2 succeeds the 50% harvest roll; a failed harvest awards nothing.
      final (after, _) = state.harvestCrop(allotmentPlotId, Random(2));

      // Farming.harvestPlot: mastery for growth time x quantity / divider,
      // with the growth time in seconds read as milliseconds.
      final product = testItems.byId(allotmentCrop.productId);
      final quantity = after.inventory.countOfItem(product);
      final growthSeconds = state.cropGrowthTicks(allotmentCrop) / 10;
      final expectedMasteryXp = state.masteryXpPerAction(
        allotmentCrop,
        actionTime:
            growthSeconds / 1000 * quantity / allotmentCrop.masteryXPDivider,
      );
      expect(
        expectedMasteryXp,
        greaterThan(state.masteryXpPerAction(allotmentCrop)),
      );

      expect(after.actionState(allotmentCrop.id).masteryXp, expectedMasteryXp);
      expect(
        after.skillState(Skill.farming).masteryPoolXp,
        masteryPoolXpForMasteryXp(expectedMasteryXp, skillLevel: 1),
      );
    });

    test('failed harvest awards no mastery XP', () {
      final seed = testItems.byId(allotmentCrop.seedId);
      var state = GlobalState.empty(testRegistries).copyWith(
        inventory: Inventory.fromItems(testItems, [
          ItemStack(seed, count: allotmentCrop.seedCost),
        ]),
      );
      state = state.plantCrop(allotmentPlotId, allotmentCrop, Random(0));
      state = state.copyWith(
        plotStates: {
          allotmentPlotId: PlotState(
            cropId: allotmentCrop.id,
            growthTicksRemaining: 0,
            isDead: true,
          ),
        },
      );

      // The crop died as it finished growing (Farming.clearDeadPlot).
      final (after, _) = state.harvestCrop(allotmentPlotId, Random(0));

      expect(after.actionState(allotmentCrop.id).masteryXp, 0);
      expect(after.skillState(Skill.farming).masteryPoolXp, 0);
    });
  });

  // Farming.harvestPlot runs the shared skill formulas over the crop's own
  // mastery and pool bonuses (farming2.js, skill.js).
  group('Melvor harvest formulas', () {
    late FarmingCrop potatoes;
    late FarmingCategory allotments;
    late MelvorId plotId;

    setUpAll(() {
      allotments = testRegistries.farmingCategories.firstWhere(
        (c) => c.name == 'Allotments',
      );
      potatoes = testRegistries.farming
          .cropsForCategory(allotments.id)
          .firstWhere((c) => c.unlockLevel == 1);
      plotId = testRegistries.farming.initialPlots().first;
    });

    GlobalState atMastery(int level) => GlobalState.test(
      testRegistries,
      actionStates: {
        potatoes.id: ActionState(masteryXp: startXpForLevel(level)),
      },
      plotStates: {
        plotId: PlotState(cropId: potatoes.id, growthTicksRemaining: 0),
      },
    );

    test('mastery 99 multiplies the harvest', () {
      // modifyPrimaryProductQuantity: 5 base + 0.4 x 99 mastery = 44.6,
      // +20% (mastery 99) = 53.52, floored, then x2 (Allotments).
      expect(
        atMastery(99).rollHarvestQuantity(potatoes, allotments, Random(1)),
        106,
      );
      expect(
        atMastery(1).rollHarvestQuantity(potatoes, allotments, Random(1)),
        10,
      );
    });

    test('mastery 99 takes 10% off the growth time', () {
      // getRecipeInterval: the mastery 99 skillInterval of -10%.
      expect(atMastery(1).cropGrowthTicks(potatoes), potatoes.growthTicks);
      expect(
        atMastery(99).cropGrowthTicks(potatoes),
        (potatoes.growthTicks * 0.9).round(),
      );
    });

    test('seeds return only once farmingSeedReturn is above 1', () {
      final seed = testItems.byId(potatoes.seedId);
      int seedsFrom(GlobalState state, int randomSeed) {
        final (after, _) = state.harvestCrop(plotId, Random(randomSeed));
        return after.inventory.countOfItem(seed);
      }

      // Mastery 1 gives a farmingSeedReturn of 0.07: never a seed.
      for (var i = 0; i < 20; i++) {
        expect(seedsFrom(atMastery(1), i), 0);
      }
      // Mastery 99 gives 0.067 x 99 + 1.4 = 8: round(random x 8) seeds.
      final returned = [
        for (var i = 0; i < 40; i++) seedsFrom(atMastery(99), i),
      ];
      expect(returned, everyElement(inInclusiveRange(0, 8)));
      expect(returned.any((count) => count > 4), isTrue);
    });

    test('a harvest can find a mastery token', () {
      final tokenId = testRegistries.drops
          .masteryTokenForSkill(Skill.farming)!
          .itemId;
      // With every roll succeeding the token always drops.
      final (after, _) = atMastery(1).harvestCrop(plotId, _AlwaysRolls());
      expect(after.inventory.countById(tokenId), greaterThan(0));
    });
  });

  // Into the Abyss's Abyssal Compost: +50% harvest, no seed refunds, and its
  // Compost All cost is in Abyssal Pieces (item.js CompostItem,
  // farming2.js Farming.harvestPlot and compostAllOnClick).
  group('Abyssal Compost', () {
    late FarmingCrop potatoes;
    late FarmingCategory allotments;
    late List<FarmingPlot> allotmentPlots;
    late MelvorId plotId;
    late Item abyssalCompost;
    late Item weirdGloop;
    late Registries abyss;

    setUpAll(() async {
      abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
      allotments = abyss.farmingCategories.firstWhere(
        (c) => c.name == 'Allotments',
      );
      potatoes = abyss.farming
          .cropsForCategory(allotments.id)
          .firstWhere((c) => c.unlockLevel == 1);
      allotmentPlots = abyss.farming.plotsForCategory(allotments.id);
      plotId = allotmentPlots.first.id;
      abyssalCompost = abyss.items.byId(
        const MelvorId('melvorItA:Abyssal_Compost'),
      );
      weirdGloop = abyss.items.byId(const MelvorId('melvorD:Weird_Gloop'));
    });

    test('parses its harvest bonus, seed refund flag and compost-all cost', () {
      expect(abyssalCompost.harvestBonus, 50);
      expect(abyssalCompost.disablesSeedRefund, isTrue);
      expect(
        abyssalCompost.compostAllCost,
        const CurrencyStack(Currency.abyssalPieces, 2000),
      );
      // Weird Gloop's harvestBonus of 20 is +20%, and its Compost All cost
      // is the 2,000 GP default.
      expect(weirdGloop.harvestBonus, 20);
      expect(weirdGloop.disablesSeedRefund, isFalse);
      expect(weirdGloop.compostAllCost, const CurrencyStack(Currency.gp, 2000));
    });

    test('a plot with it gives no seeds back, even at mastery 99', () {
      final seed = abyss.items.byId(potatoes.seedId);
      // Mastery 99 gives a farmingSeedReturn of 8, so without the flag most
      // harvests return seeds.
      GlobalState planted(List<Item> compost) => GlobalState.test(
        abyss,
        actionStates: {
          potatoes.id: ActionState(masteryXp: startXpForLevel(99)),
        },
        plotStates: {
          plotId: PlotState(
            cropId: potatoes.id,
            growthTicksRemaining: 0,
            compostItems: compost,
          ),
        },
      );
      int seedsFrom(GlobalState state, int randomSeed) {
        final (after, _) = state.harvestCrop(plotId, Random(randomSeed));
        return after.inventory.countOfItem(seed);
      }

      final fullCompost = testCompost(compostValue: 50);
      final withRefund = [
        for (var i = 0; i < 20; i++) seedsFrom(planted([fullCompost]), i),
      ];
      expect(withRefund.any((count) => count > 0), isTrue);

      final abyssal = List.filled(10, abyssalCompost);
      for (var i = 0; i < 20; i++) {
        expect(seedsFrom(planted(abyssal), i), 0);
      }
    });

    test('its harvest bonus applies once, however many were used', () {
      // Melvor's plot holds one compost item (Farming.compostPlot).
      final plot = PlotState(compostItems: List.filled(10, abyssalCompost));
      expect(plot.compostApplied, 50);
      expect(plot.harvestBonusApplied, 50);
    });

    test('Plant All with it costs 5,000 GP and 2,000 Abyssal Pieces', () {
      final state = GlobalState.empty(abyss);
      expect(state.plantAllCost(abyssalCompost).costs, const [
        CurrencyStack(Currency.gp, 5000),
        CurrencyStack(Currency.abyssalPieces, 2000),
      ]);
      // GP-priced compost adds to the GP cost.
      expect(state.plantAllCost(weirdGloop).costs, const [
        CurrencyStack(Currency.gp, 7000),
      ]);
      expect(state.plantAllCost(null).costs, const [
        CurrencyStack(Currency.gp, 5000),
      ]);
    });

    test('Plant All with it needs and spends the Abyssal Pieces', () {
      final seed = abyss.items.byId(potatoes.seedId);
      final base = GlobalState.empty(abyss);
      GlobalState withCurrencies(Map<Currency, int> currencies) =>
          base.copyWith(
            currencies: currencies,
            unlockedPlots: {
              ...base.unlockedPlots,
              for (final p in allotmentPlots) p.id,
            },
            inventory: Inventory.fromItems(abyss.items, [
              ItemStack(seed, count: potatoes.seedCost * 20),
              ItemStack(abyssalCompost, count: 200),
            ]),
          );
      GlobalState? plantAll(GlobalState state) => state.plantAllCrops(
        allotments.id,
        potatoes,
        abyssalCompost,
        Random(0),
      );

      expect(plantAll(withCurrencies({Currency.gp: 100000})), isNull);

      final after = plantAll(
        withCurrencies({Currency.gp: 6000, Currency.abyssalPieces: 2500}),
      )!;
      expect(after.gp, 1000);
      expect(after.currency(Currency.abyssalPieces), 500);
      expect(after.plotStates[plotId]!.disablesSeedRefund, isTrue);
    });
  });
}

/// A [Random] whose every roll succeeds: nextDouble is always 0.
class _AlwaysRolls implements Random {
  @override
  double nextDouble() => 0;

  @override
  int nextInt(int max) => 0;

  @override
  bool nextBool() => true;
}
