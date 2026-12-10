import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

// Melvor farming2.js Farming.plantPlot: once the seeds are paid, planting
// emits a FarmingPlantActionEvent (gameEvents.js). Consumables whose
// `consumesOn` is FarmingPlantAction (Seed Pouch, the Candelabra) and
// potions that charge on it (Gloomgrowth) are spent by it, narrowed by the
// matcher's categoryIDs (FarmingPlantActionEventMatcher.doesEventMatch).
void main() {
  late Registries registries;

  setUpAll(() async {
    await loadTestRegistries();
    registries = await loadCachedRegistries(
      expansions: {Expansion.atlasOfDiscovery, Expansion.intoTheAbyss},
    );
  });

  FarmingCrop cropIn(MelvorId categoryId) =>
      registries.farming.crops.firstWhere(
        (crop) =>
            crop.categoryId == categoryId &&
            crop.placement.realm.id == const MelvorId('melvorD:Melvor'),
      );

  MelvorId plotFor(GlobalState state, MelvorId categoryId) => registries.farming
      .plotsForCategory(categoryId)
      .firstWhere((plot) => state.unlockedPlots.contains(plot.id))
      .id;

  /// A level 99 farmer with every Melvor-realm plot unlocked.
  GlobalState farmer() => GlobalState.empty(registries)
      .addSkillXp(Skill.farming, 20000000)
      .copyWith(
        unlockedPlots: {
          for (final category in registries.farming.categories)
            for (final plot in registries.farming.plotsForCategory(category.id))
              if (plot.abyssalLevel == 0) plot.id,
        },
      );

  /// A player holding [consumable] x50 in the consumable slot and plenty of
  /// seeds for [crop].
  GlobalState equipped(String consumable, FarmingCrop crop) {
    final (equipment, _) = const Equipment.empty().equipStackedItem(
      registries.items.byId(MelvorId(consumable)),
      EquipmentSlot.consumable,
      50,
    );
    return farmer().copyWith(
      equipment: equipment,
      inventory: Inventory.fromItems(registries.items, [
        ItemStack(registries.items.byId(crop.seedId), count: 100),
      ]),
    );
  }

  int left(GlobalState state) =>
      state.equipment.stackCountInSlot(EquipmentSlot.consumable);

  const allotment = MelvorId('melvorD:Allotment');

  test('planting an allotment spends a Seed Pouch', () {
    final crop = cropIn(allotment);
    final state = equipped('melvorF:Seed_Pouch', crop);
    final planted = state.plantCrop(plotFor(state, allotment), crop, Random(0));
    expect(left(planted), 49);
  });

  test('planting a herb keeps the Seed Pouch (Allotments only)', () {
    final crop = cropIn(FarmingRegistry.herbCategory);
    final state = equipped('melvorF:Seed_Pouch', crop);
    final planted = state.plantCrop(
      plotFor(state, FarmingRegistry.herbCategory),
      crop,
      Random(0),
    );
    expect(left(planted), 50);
  });

  test('planting a tree spends the Candelabra', () {
    final crop = cropIn(FarmingRegistry.treeCategory);
    final state = equipped('melvorAoD:Candelabra_Lit', crop);
    final planted = state.plantCrop(
      plotFor(state, FarmingRegistry.treeCategory),
      crop,
      Random(0),
    );
    expect(left(planted), 49);
  });

  test('Plant All spends a Seed Pouch per plot planted', () {
    final crop = cropIn(allotment);
    final state = equipped(
      'melvorF:Seed_Pouch',
      crop,
    ).addCurrency(Currency.gp, 100000);
    final plots = registries.farming
        .plotsForCategory(allotment)
        .where((plot) => state.unlockedPlots.contains(plot.id))
        .length;
    final planted = state.plantAllCrops(allotment, crop, null, 0, Random(0))!;
    expect(plots, greaterThan(0));
    expect(left(planted), 50 - plots);
  });

  test('planting spends a Gloomgrowth charge on its categories only', () {
    final gloomgrowth = registries.items.byId(
      const MelvorId('melvorItA:Gloomgrowth_Potion_I'),
    );
    // Selecting drinks one of the two bottles. Gloomgrowth I holds one
    // charge, so spending it drinks the other (auto-reuse).
    int bottlesLeft(GlobalState state) =>
        state.inventory.countOfItem(gloomgrowth);

    GlobalState plant(MelvorId categoryId) {
      final crop = cropIn(categoryId);
      final state = farmer()
          .copyWith(
            inventory: Inventory.fromItems(registries.items, [
              ItemStack(registries.items.byId(crop.seedId), count: 100),
              ItemStack(gloomgrowth, count: 2),
            ]),
          )
          .selectPotion(Skill.farming.id, gloomgrowth.id);
      return state.plantCrop(plotFor(state, categoryId), crop, Random(0));
    }

    expect(bottlesLeft(plant(allotment)), 0);
    expect(bottlesLeft(plant(FarmingRegistry.treeCategory)), 1);
  });
}
