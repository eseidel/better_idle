import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Into the Abyss's abyssal crops and Special plots (farming2.js): crops
/// gated on level 99 and an abyssal level that grant abyssal XP, and
/// Special plots bought with Abyssal Pieces at an abyssal level.
void main() {
  late Registries abyss;
  late FarmingCrop potato;
  late FarmingCrop vein;
  late FarmingPlot allotmentPlot;
  late FarmingPlot specialPlot;

  const special = MelvorId('melvorItA:Special');
  const allotment = MelvorId('melvorD:Allotment');

  setUpAll(() async {
    await loadTestRegistries();
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
    FarmingCrop crop(String id) => abyss.farming.cropById(
      ActionId(Skill.farming.id, MelvorId('melvorItA:$id')),
    )!;
    potato = crop('Abyssal_Potato');
    vein = crop('Abyssal_Vein');
    allotmentPlot = abyss.farming.plotsForCategory(allotment).first;
    specialPlot = abyss.farming.plotById(
      const MelvorId('melvorItA:SpecialPlot1'),
    )!;
  });

  /// A level 99 farmer at [abyssalLevel] with the Abyssal realm open, the
  /// first allotment plot and [plots] unlocked, holding [seeds] of each
  /// crop's seeds and [abyssalPieces].
  GlobalState farmer({
    int abyssalLevel = 1,
    Set<MelvorId> plots = const {},
    Map<MelvorId, PlotState> plotStates = const {},
    int seeds = 0,
    int abyssalPieces = 0,
    bool realmOpen = true,
  }) => GlobalState.test(
    abyss,
    skillStates: {
      Skill.farming: SkillState(
        xp: startXpForLevel(99),
        masteryPoolXp: 0,
        abyssalXp: startXpForAbyssalLevel(abyssalLevel),
      ),
    },
    unlockedPlots: {allotmentPlot.id, ...plots},
    plotStates: plotStates,
    inventory: Inventory.fromItems(abyss.items, [
      if (seeds > 0)
        for (final crop in [potato, vein])
          ItemStack(abyss.items.byId(crop.seedId), count: seeds),
    ]),
    currencies: {if (abyssalPieces > 0) Currency.abyssalPieces: abyssalPieces},
    dungeonCompletions: {
      if (realmOpen) const MelvorId('melvorItA:Into_The_Abyss'): 1,
    },
  );

  /// A plot of [crop] ready to harvest, composted so it can't fail.
  PlotState ready(FarmingCrop crop) => PlotState(
    cropId: crop.id,
    growthTicksRemaining: 0,
    compostItems: [abyss.items.byName('Weird Gloop')],
  );

  test('abyssal crops and Special plots load with Into the Abyss only', () {
    expect(
      testRegistries.farming.crops.where(
        (c) => c.placement.realm != Realm.melvor,
      ),
      isEmpty,
    );
    final abyssal = abyss.farming.crops.where(
      (c) => c.placement.realm == Realm.abyssal,
    );
    expect(abyssal, hasLength(31));
    // ...and the Eternity Tree, the one eternal crop.
    expect(
      abyss.farming.crops.where((c) => c.placement.realm == Realm.eternal),
      hasLength(1),
    );
    expect(potato.unlockLevel, 99);
    expect(potato.placement.abyssalLevel, 1);
    expect(potato.placement.abyssalXp, 107);
    expect(potato.xp, 0);

    final specialCategory = abyss.farming.categoryById(special)!;
    expect(specialCategory.realm, Realm.abyssal);
    expect(specialCategory.returnSeeds, isFalse);
    expect(specialCategory.giveXPOnPlant, isTrue);
    expect(specialCategory.scaleXPWithQuantity, isFalse);
    expect(abyss.farming.plotsForCategory(special), hasLength(6));
    expect(specialPlot.abyssalLevel, 7);
    expect(
      specialPlot.currencyCosts.costs.single.currency,
      Currency.abyssalPieces,
    );

    expect(
      abyss.farming.categoriesForRealm(Realm.melvor).map((c) => c.id),
      isNot(contains(special)),
    );
    expect(
      abyss.farming.categoriesForRealm(Realm.abyssal).map((c) => c.id),
      containsAll([allotment, special]),
    );
    expect(farmer().realmsForSkill(Skill.farming), [
      Realm.melvor,
      Realm.abyssal,
    ]);
  });

  test('planting an abyssal crop needs its abyssal level and realm', () {
    expect(
      () => farmer(
        seeds: 10,
        realmOpen: false,
      ).plantCrop(allotmentPlot.id, potato, Random(0)),
      throwsStateError,
    );
    final planted = farmer(
      seeds: 10,
    ).plantCrop(allotmentPlot.id, potato, Random(0));
    expect(planted.plotStates[allotmentPlot.id]!.cropId, potato.id);
  });

  test('the seed picker offers only the selected realm', () {
    final state = farmer(seeds: 10);
    expect(state.plantableCrops(allotment, realm: Realm.abyssal), [potato]);
    expect(state.plantableCrops(allotment), isEmpty);
    // Abyssal Vein needs abyssal level 7.
    expect(state.plantableCrops(special, realm: Realm.abyssal), isEmpty);
    expect(
      farmer(
        seeds: 10,
        abyssalLevel: 7,
      ).plantableCrops(special, realm: Realm.abyssal),
      [vein],
    );
  });

  // Farming.harvestPlot: abyssal XP is baseAbyssalExperience, times the
  // harvest for a category that scales XP with quantity.
  test('harvesting an abyssal crop grants abyssal XP', () {
    final state = farmer(plotStates: {allotmentPlot.id: ready(potato)});
    final (harvested, _) = state.harvestCrop(allotmentPlot.id, Random(1));
    final farming = harvested.skillState(Skill.farming);
    final quantity = harvested.inventory.countOfItem(
      abyss.items.byId(potato.productId),
    );
    expect(quantity, greaterThan(0));
    expect(farming.xp, startXpForLevel(99));
    expect(
      farming.abyssalXp - startXpForAbyssalLevel(1),
      potato.placement.abyssalXp * quantity,
    );
  });

  // Farming.harvestPlot: rewards.addAbyssalXP, so Skill.modifyAbyssalXP
  // applies Farming's abyssalSkillXP.
  test("abyssalSkillXP raises an abyssal crop's abyssal XP", () {
    final state = farmer(
      plotStates: {allotmentPlot.id: ready(potato)},
    ).copyWith(equipment: ringWithModifier('abyssalSkillXP', 100));
    final (harvested, _) = state.harvestCrop(allotmentPlot.id, Random(1));
    final quantity = harvested.inventory.countOfItem(
      abyss.items.byId(potato.productId),
    );
    expect(quantity, greaterThan(0));
    expect(
      harvested.skillState(Skill.farming).abyssalXp - startXpForAbyssalLevel(1),
      potato.placement.abyssalXp * quantity * 2,
    );
  });

  test('a Special crop grants its abyssal XP once and no seeds', () {
    final state = farmer(
      abyssalLevel: 7,
      plots: {specialPlot.id},
      plotStates: {specialPlot.id: ready(vein)},
    );
    final (harvested, _) = state.harvestCrop(specialPlot.id, Random(1));
    expect(
      harvested.skillState(Skill.farming).abyssalXp - startXpForAbyssalLevel(7),
      vein.placement.abyssalXp,
    );
    expect(harvested.inventory.countOfItem(abyss.items.byId(vein.seedId)), 0);
  });

  // Farming.harvestPlot: an Into the Abyss tree rolls
  // regainAbyssalTreeSeedChance for one seed back.
  test('an abyssal tree can give its seed back', () {
    final tree = abyss.farming.crops.firstWhere(
      (c) =>
          c.categoryId == const MelvorId('melvorD:Tree') &&
          c.placement.realm == Realm.abyssal,
    );
    final treePlot = abyss.farming
        .plotsForCategory(const MelvorId('melvorD:Tree'))
        .first;
    int seedsAfterHarvest(num chance, {PlotState? plot}) {
      final state = GlobalState.test(
        abyss,
        unlockedPlots: {treePlot.id},
        plotStates: {treePlot.id: plot ?? ready(tree)},
        equipment: ringWithModifier('regainAbyssalTreeSeedChance', chance),
      );
      final (harvested, _) = state.harvestCrop(treePlot.id, Random(1));
      return harvested.inventory.countOfItem(abyss.items.byId(tree.seedId));
    }

    expect(seedsAfterHarvest(0), 0);
    expect(seedsAfterHarvest(100), 1);
    // Abyssal Compost's disableSeedRefund turns this roll off too.
    final abyssalCompost = PlotState(
      cropId: tree.id,
      growthTicksRemaining: 0,
      compostItems: List.filled(
        10,
        abyss.items.byId(const MelvorId('melvorItA:Abyssal_Compost')),
      ),
    );
    expect(seedsAfterHarvest(100, plot: abyssalCompost), 0);
  });

  test('a Special plot needs its abyssal level and Abyssal Pieces', () {
    const cost = 100000;
    expect(farmer(abyssalPieces: cost).unlockPlot(specialPlot.id), isNull);
    expect(
      farmer(abyssalPieces: cost).unmetPlotRequirement(specialPlot),
      'Need Farming abyssal level 7',
    );
    expect(
      farmer(
        abyssalLevel: 7,
        abyssalPieces: cost - 1,
      ).unlockPlot(specialPlot.id),
      isNull,
    );
    final unlocked = farmer(
      abyssalLevel: 7,
      abyssalPieces: cost,
    ).unlockPlot(specialPlot.id)!;
    expect(unlocked.unlockedPlots, contains(specialPlot.id));
    expect(unlocked.currency(Currency.abyssalPieces), 0);
  });
}
