import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';
import 'test_modifiers.dart';

/// Runs [ticks] of the state's active action and returns the built state.
GlobalState _run(GlobalState state, int ticks, {int seed = 0}) {
  final builder = StateUpdateBuilder(state);
  consumeTicks(builder, ticks, random: Random(seed));
  return builder.build();
}

void main() {
  setUpAll(loadTestRegistries);

  group('statistics recorded by the tick loop', () {
    test('counts skill actions, time and items gained', () {
      final tree = testRegistries.woodcuttingAction('Normal Tree');
      var state = GlobalState.empty(
        testRegistries,
      ).startAction(tree, random: Random(0));
      // Five 3s completions.
      state = _run(state, 150);

      final stats = state.statistics;
      expect(stats.skillStat(Skill.woodcutting, SkillStat.actions), 5);
      expect(stats.skillStat(Skill.woodcutting, SkillStat.ticksSpent), 150);
      final logs = testRegistries.items.byName('Normal Logs');
      expect(
        stats.skillStat(Skill.woodcutting, SkillStat.itemsGained),
        state.inventory.countOfItem(logs),
      );
      expect(stats.hasSkillStats(Skill.fishing), isFalse);
    });

    test('folds the batch in only when the builder builds', () {
      final tree = testRegistries.woodcuttingAction('Normal Tree');
      final state = GlobalState.empty(
        testRegistries,
      ).startAction(tree, random: Random(0));
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 30, random: Random(0));
      expect(builder.state.statistics.hasSkillStats(Skill.woodcutting), false);
      final built = builder.build();
      expect(
        built.statistics.skillStat(Skill.woodcutting, SkillStat.actions),
        1,
      );
      // Building again does not count the batch twice.
      expect(
        builder.build().statistics.skillStat(
          Skill.woodcutting,
          SkillStat.actions,
        ),
        1,
      );
    });

    test('accumulates across batches', () {
      final tree = testRegistries.woodcuttingAction('Normal Tree');
      var state = GlobalState.empty(
        testRegistries,
      ).startAction(tree, random: Random(0));
      state = _run(state, 30);
      state = _run(state, 30, seed: 1);
      expect(
        state.statistics.skillStat(Skill.woodcutting, SkillStat.actions),
        2,
      );
    });

    test('cooking counts burnt food as failures and inputs as used', () {
      final shrimp = testRegistries.cookingAction('Shrimp');
      final raw = testRegistries.items.byName('Raw Shrimp');
      var state = GlobalState.test(
        testRegistries,
        inventory: Inventory.fromItems(testRegistries.items, [
          ItemStack(raw, count: 100),
        ]),
      ).startAction(shrimp, random: Random(0));
      state = _run(state, 20 * ticksFromDuration(shrimp.meanDuration));

      final stats = state.statistics;
      final actions = stats.skillStat(Skill.cooking, SkillStat.actions);
      final failures = stats.skillStat(Skill.cooking, SkillStat.failures);
      expect(actions, greaterThan(0));
      // At mastery 1 the success rate is 70%, so 20 cooks burn some.
      expect(failures, greaterThan(0));
      expect(stats.skillStat(Skill.cooking, SkillStat.itemsUsed), actions);
      expect(
        stats.skillStat(Skill.cooking, SkillStat.itemsGained),
        actions - failures,
      );
    });

    test('thieving counts GP stolen and failed pickpockets', () {
      final man = testRegistries.thievingAction('Man');
      var state = GlobalState.empty(
        testRegistries,
      ).startAction(man, random: Random(0));
      state = _run(state, 2000);

      final stats = state.statistics;
      final stolen = stats.skillStat(Skill.thieving, SkillStat.gpEarned);
      expect(stolen, greaterThan(0));
      expect(
        stats.skillStat(Skill.thieving, SkillStat.failures),
        greaterThan(0),
      );
      expect(stats.generalStat(GeneralStat.gpEarned), state.gp);
    });

    test('combat counts damage, hits and time fighting', () {
      final plant = testRegistries.combatAction('Plant');
      var state = GlobalState.empty(
        testRegistries,
      ).startAction(plant, random: Random(0));
      state = _run(state, 600);

      final stats = state.statistics;
      expect(stats.generalStat(GeneralStat.damageDealt), greaterThan(0));
      expect(
        stats.generalStat(GeneralStat.attacksHit) +
            stats.generalStat(GeneralStat.attacksMissed),
        greaterThan(0),
      );
      // Respawn waits are not time spent fighting.
      expect(
        stats.skillStat(Skill.combat, SkillStat.ticksSpent),
        allOf(greaterThan(0), lessThanOrEqualTo(600)),
      );
      expect(stats.totalMonsterKills, stats.monsterKillCount(plant.id.localId));
    });

    test('combat counts per-monster hits, damage and sightings', () {
      final plant = testRegistries.combatAction('Plant');
      var state = GlobalState.empty(
        testRegistries,
      ).startAction(plant, random: Random(0));
      state = _run(state, 600);

      final stats = state.statistics;
      final id = plant.id.localId;
      int stat(MonsterStat s) => stats.monsterStat(id, s);
      // Only the Plant was fought, so its counters match the general ones.
      expect(stat(MonsterStat.damageDealt), greaterThan(0));
      expect(
        stat(MonsterStat.damageDealt),
        stats.generalStat(GeneralStat.damageDealt),
      );
      expect(
        stat(MonsterStat.playerHits),
        stats.generalStat(GeneralStat.attacksHit),
      );
      expect(
        stat(MonsterStat.playerMisses),
        stats.generalStat(GeneralStat.attacksMissed),
      );
      expect(
        stat(MonsterStat.damageTaken),
        stats.generalStat(GeneralStat.damageTaken),
      );
      expect(
        stat(MonsterStat.monsterHits) + stat(MonsterStat.monsterMisses),
        greaterThan(0),
      );
      // Every kill was seen first; the fight in progress may be one more.
      expect(
        stat(MonsterStat.seen),
        inInclusiveRange(
          stats.monsterKillCount(id),
          stats.monsterKillCount(id) + 1,
        ),
      );
      expect(stat(MonsterStat.ranAway), 0);
    });

    test('leaving a live fight counts as running away; dying does not', () {
      final plant = testRegistries.combatAction('Plant');
      final id = plant.id.localId;
      var state = GlobalState.empty(
        testRegistries,
      ).startAction(plant, random: Random(0));
      // Still spawning: nothing to run from.
      expect(
        state.clearAction().statistics.monsterStat(id, MonsterStat.ranAway),
        0,
      );
      // Run until the plant has spawned and is alive.
      while (state.combatProgress!.isSpawning) {
        state = _run(state, 1);
      }
      expect(
        state.clearAction().statistics.monsterStat(id, MonsterStat.ranAway),
        1,
      );
      final died = StateUpdateBuilder(state)
        ..stopAction(ActionStopReason.playerDied);
      expect(died.build().statistics.monsterStat(id, MonsterStat.ranAway), 0);
    });

    test('passive cooking counts passive cooks and passive time', () {
      final shrimp = testRegistries.cookingAction('Shrimp');
      final furnace = testRegistries.cooking.actions.firstWhere(
        (a) => a.isInCategory('Furnace'),
      );
      final furnaceInput = testRegistries.items.byId(
        furnace.recipe.inputs.keys.first,
      );
      final empty = GlobalState.empty(testRegistries);
      var state = empty
          .copyWith(
            cooking: empty.cooking
                .withAreaState(
                  CookingArea.fire,
                  CookingAreaState(recipeId: shrimp.id),
                )
                .withAreaState(
                  CookingArea.furnace,
                  CookingAreaState(recipeId: furnace.id),
                ),
            inventory: empty.inventory
                .adding(
                  ItemStack(
                    testRegistries.items.byName('Raw Shrimp'),
                    count: 1000,
                  ),
                )
                .adding(ItemStack(furnaceInput, count: 1000)),
          )
          .startAction(shrimp, random: Random(0));
      // Long enough for a few passive furnace cooks.
      final ticks = 4 * state.passiveCookingTicks(furnace);
      state = _run(state, ticks);

      final stats = state.statistics;
      expect(
        stats.skillStat(Skill.cooking, SkillStat.passiveActions),
        greaterThanOrEqualTo(3),
      );
      expect(stats.skillStat(Skill.cooking, SkillStat.passiveTicks), ticks);
      // Passive time is kept apart from the active cooking time.
      expect(stats.skillStat(Skill.cooking, SkillStat.ticksSpent), ticks);
    });

    test('a bonfire counts as lit and its burning time as passive', () {
      final logs =
          testRegistries.firemakingAction('Burn Normal Logs')
              as FiremakingAction;
      final logItem = testRegistries.items.byName('Normal Logs');
      var state = GlobalState.test(
        testRegistries,
        inventory: Inventory.fromItems(testRegistries.items, [
          ItemStack(logItem, count: 100),
        ]),
      ).startBonfire(logs, Random(0)).startAction(logs, random: Random(0));
      final bonfireTicks = state.bonfire.ticksRemaining;
      state = _run(state, 50);

      final stats = state.statistics;
      expect(stats.skillStat(Skill.firemaking, SkillStat.passiveActions), 1);
      expect(
        stats.skillStat(Skill.firemaking, SkillStat.passiveTicks),
        bonfireTicks < 50 ? bonfireTicks : 50,
      );
    });

    test('auto-eat counts food eaten and HP healed', () {
      final shrimp = testRegistries.items.byName('Shrimp');
      final state = GlobalState.test(
        testRegistries,
        health: const HealthState(lostHp: 9),
        equipment: Equipment(
          foodSlots: [ItemStack(shrimp, count: 5), null, null],
          selectedFoodSlot: 0,
        ),
      );
      final builder = StateUpdateBuilder(state)
        ..tryAutoEat(
          const TestModifiers({
            'autoEatThreshold': 50,
            'autoEatEfficiency': 100,
            'autoEatHPLimit': 100,
          }),
        );
      final stats = builder.build().statistics;
      expect(stats.generalStat(GeneralStat.foodEaten), 1);
      expect(stats.generalStat(GeneralStat.hpFromFood), shrimp.healsFor(10));
      expect(stats.itemStat(shrimp.id, ItemStat.timesEaten), 1);
      expect(
        stats.itemStat(shrimp.id, ItemStat.healedFor),
        shrimp.healsFor(10),
      );
    });

    test('the death penalty counts the item lost', () {
      final helmet = testRegistries.items.byName('Bronze Helmet');
      final builder = StateUpdateBuilder(
        GlobalState.test(
          testRegistries,
          equipment: Equipment(
            foodSlots: const [null, null, null],
            selectedFoodSlot: 0,
            gearSlots: {EquipmentSlot.helmet: helmet},
          ),
        ),
      );
      // Roll slots until the helmet's comes up.
      for (var seed = 0; seed < 100; seed++) {
        final lost = builder.applyDeathPenalty(Random(seed)).itemLost;
        if (lost != null) break;
      }
      final stats = builder.build().statistics;
      expect(stats.itemStat(helmet.id, ItemStat.lostToDeath), 1);
    });

    test('prayer points count when earned and when spent', () {
      final thickSkin = testRegistries.prayers.byId(
        const MelvorId('melvorF:Thick_Skin'),
      );
      final builder =
          StateUpdateBuilder(
              GlobalState.test(
                testRegistries,
                prayer: PrayerState(active: {thickSkin.id}),
              ),
            )
            ..addPrayerPoints(10)
            ..drainPrayer(PrayerTrigger.playerAttack, Random(0));
      final stats = builder.build().statistics;
      expect(stats.generalStat(GeneralStat.prayerPointsEarned), 10);
      expect(
        stats.generalStat(GeneralStat.prayerPointsSpent),
        thickSkin.pointsPerPlayer,
      );
    });

    test('dying counts deaths', () {
      final builder = StateUpdateBuilder(GlobalState.test(testRegistries))
        ..killPlayer(Random(0), killedBy: 'Plant')
        ..stats.recordKilledBy(const MelvorId('melvorD:Plant'));
      final stats = builder.build().statistics;
      expect(stats.generalStat(GeneralStat.deaths), 1);
      expect(stats.killedByCount(const MelvorId('melvorD:Plant')), 1);
    });
  });

  group('statistics recorded by player actions', () {
    test('selling counts items sold and GP from sales', () {
      final logs = testRegistries.items.byName('Normal Logs');
      final state = GlobalState.test(
        testRegistries,
        inventory: Inventory.fromItems(testRegistries.items, [
          ItemStack(logs, count: 5),
        ]),
      ).sellItem(ItemStack(logs, count: 5));
      final stats = state.statistics;
      expect(stats.generalStat(GeneralStat.itemsSold), 5);
      expect(stats.generalStat(GeneralStat.gpFromSales), state.gp);
      expect(stats.generalStat(GeneralStat.gpEarned), state.gp);
      expect(stats.itemStat(logs.id, ItemStat.timesSold), 5);
      expect(stats.itemStat(logs.id, ItemStat.gpFromSale), state.gp);
    });

    test('opening counts times opened', () {
      final egg = testRegistries.items.byName('Bird Nest');
      final state = GlobalState.test(
        testRegistries,
        inventory: Inventory.fromItems(testRegistries.items, [
          ItemStack(egg, count: 3),
        ]),
      );
      final (opened, result) = state.openItems(
        egg,
        count: 2,
        random: Random(0),
      );
      expect(
        opened.statistics.itemStat(egg.id, ItemStat.timesOpened),
        result.openedCount,
      );
      expect(result.openedCount, 2);
    });

    test('burying counts times buried', () {
      final bones = testRegistries.items.byName('Bones');
      final state = GlobalState.test(
        testRegistries,
        inventory: Inventory.fromItems(testRegistries.items, [
          ItemStack(bones, count: 4),
        ]),
      ).buryBones(bones, 3);
      expect(state.statistics.itemStat(bones.id, ItemStat.timesBuried), 3);
    });

    test('burying bones counts prayer points earned', () {
      final bones = testRegistries.items.byName('Bones');
      final state = GlobalState.test(
        testRegistries,
        inventory: Inventory.fromItems(testRegistries.items, [
          ItemStack(bones, count: 4),
        ]),
      ).buryBones(bones, 3);
      expect(
        state.statistics.generalStat(GeneralStat.prayerPointsEarned),
        state.prayer.points,
      );
    });

    test('shop purchases count purchases and GP spent', () {
      final state = GlobalState.test(
        testRegistries,
        gp: 1000000,
      ).purchaseShopItem(const MelvorId('melvorD:Extra_Bank_Slot'));
      final stats = state.statistics;
      expect(stats.generalStat(GeneralStat.shopPurchases), 1);
      expect(stats.generalStat(GeneralStat.gpSpentInShop), 1000000 - state.gp);
    });

    test('GP spent counts every GP payment, in the shop or not', () {
      var state = GlobalState.test(
        testRegistries,
        gp: 1000000,
      ).purchaseShopItem(const MelvorId('melvorD:Extra_Bank_Slot'));
      final inShop = 1000000 - state.gp;
      // Outside the shop: any GP paid through addCurrency.
      state = state.addCurrency(Currency.gp, -500);
      final stats = state.statistics;
      expect(stats.generalStat(GeneralStat.gpSpentInShop), inShop);
      expect(stats.generalStat(GeneralStat.gpSpent), inShop + 500);
      // Gaining GP is not spending it, nor is spending other currencies.
      final gained = state
          .addCurrency(Currency.gp, 100)
          .addCurrency(Currency.slayerCoins, -5);
      expect(gained.statistics.generalStat(GeneralStat.gpSpent), inShop + 500);
    });

    test('GP paid with items, as in Cartography, counts as GP spent', () {
      final state = GlobalState.test(testRegistries, gp: 1000).paying(
        const ItemCurrencyCosts(
          currencies: CurrencyCosts([CurrencyStack(Currency.gp, 300)]),
        ),
      );
      expect(state.gp, 700);
      expect(state.statistics.generalStat(GeneralStat.gpSpent), 300);
    });

    test('eating food counts food eaten', () {
      final shrimp = testRegistries.items.byName('Shrimp');
      final state = GlobalState.test(
        testRegistries,
        health: const HealthState(lostHp: 9),
        equipment: Equipment(
          foodSlots: [ItemStack(shrimp, count: 5), null, null],
          selectedFoodSlot: 0,
        ),
      ).eatSelectedFood(Random(0))!;
      expect(state.statistics.generalStat(GeneralStat.foodEaten), 1);
      expect(
        state.statistics.generalStat(GeneralStat.hpFromFood),
        shrimp.healsFor(10),
      );
      expect(state.statistics.itemStat(shrimp.id, ItemStat.timesEaten), 1);
    });
  });

  group('farming statistics', () {
    MelvorId plotId() => testRegistries.farming.initialPlots().first;

    FarmingCrop cropIn(String category) => testRegistries.farmingCrops
        .where((crop) => crop.categoryId.localId == category)
        .reduce((a, b) => a.unlockLevel <= b.unlockLevel ? a : b);

    GlobalState ready(FarmingCrop crop, {List<Item> compost = const []}) =>
        GlobalState.empty(testRegistries).copyWith(
          plotStates: {
            plotId(): PlotState(
              cropId: crop.id,
              growthTicksRemaining: 0,
              compostItems: compost,
            ),
          },
        );

    // Farming.plantPlot: SeedsPlanted counts the seeds spent.
    test('planting counts seeds', () {
      final crop = cropIn('Allotment');
      final seed = testItems.byId(crop.seedId);
      final state = GlobalState.empty(testRegistries)
          .copyWith(
            inventory: Inventory.fromItems(testItems, [
              ItemStack(seed, count: crop.seedCost),
            ]),
          )
          .plantCrop(plotId(), crop, Random(0));
      expect(
        state.statistics.generalStat(GeneralStat.seedsPlanted),
        crop.seedCost,
      );
    });

    // Farming.recordCompostStat: Compost and Weird Gloop each count.
    test('compost and gloop count separately', () {
      final compost = testItems.byName('Compost');
      final gloop = testItems.byName('Weird Gloop');
      Statistics applying(Item item) => GlobalState.empty(testRegistries)
          .copyWith(
            inventory: Inventory.fromItems(testItems, [
              ItemStack(item, count: 1),
            ]),
          )
          .applyCompost(plotId(), item)
          .statistics;
      final fromCompost = applying(compost);
      expect(fromCompost.generalStat(GeneralStat.compostUsed), 1);
      expect(fromCompost.generalStat(GeneralStat.gloopUsed), 0);
      final fromGloop = applying(gloop);
      expect(fromGloop.generalStat(GeneralStat.gloopUsed), 1);
      expect(fromGloop.generalStat(GeneralStat.compostUsed), 0);
    });

    // Farming.harvestPlot: each category counts its harvests and yield.
    test('harvests count by category', () {
      // Full compost makes the harvest certain.
      final gloop = testItems.byName('Weird Gloop');
      for (final (category, harvested, gained) in [
        (
          'Allotment',
          GeneralStat.allotmentsHarvested,
          GeneralStat.farmingFoodGained,
        ),
        ('Herb', GeneralStat.herbsHarvested, GeneralStat.herbsGained),
        ('Tree', GeneralStat.treesHarvested, GeneralStat.logsGained),
      ]) {
        final crop = cropIn(category);
        final product = testItems.byId(crop.productId);
        final (state, _) = ready(
          crop,
          compost: [gloop],
        ).harvestCrop(plotId(), Random(0));
        final stats = state.statistics;
        expect(stats.generalStat(harvested), 1, reason: category);
        expect(
          stats.generalStat(gained),
          state.inventory.countOfItem(product),
          reason: category,
        );
        expect(stats.generalStat(gained), greaterThan(0), reason: category);
      }
    });

    /// [crop] finishing its growth with [seed]'s roll.
    GlobalState grown(FarmingCrop crop, int seed) {
      final builder = StateUpdateBuilder(
        GlobalState.empty(testRegistries).copyWith(
          plotStates: {
            plotId(): PlotState(cropId: crop.id, growthTicksRemaining: 1),
          },
        ),
      );
      consumeTicks(builder, 1, random: Random(seed));
      return builder.build();
    }

    // Farming.growPlots: a crop that dies when it finishes growing counts
    // as died then, before it is cleared.
    test('a crop that dies as it grows counts a dead crop', () {
      final crop = cropIn('Allotment');
      for (var seed = 0; seed < 50; seed++) {
        final state = grown(crop, seed);
        if (!state.plotStates[plotId()]!.isDead) continue;
        expect(state.statistics.generalStat(GeneralStat.cropsDied), 1);
        return;
      }
      fail('no seed killed the crop');
    });

    // Farming.growPlots: the crop's growth time counts as time waited for
    // it, apart for crops that died.
    test('grown and dead crops count the time waited', () {
      final crop = cropIn('Allotment');
      final growth = GlobalState.empty(testRegistries).cropGrowthTicks(crop);
      var sawGrown = false;
      var sawDeath = false;
      for (var seed = 0; seed < 50 && !(sawGrown && sawDeath); seed++) {
        final state = grown(crop, seed);
        final stats = state.statistics;
        final died = state.plotStates[plotId()]!.isDead;
        expect(stats.generalStat(GeneralStat.cropsDied), died ? 1 : 0);
        expect(
          stats.generalStat(GeneralStat.ticksWaitingForCrops),
          died ? 0 : growth,
        );
        expect(
          stats.generalStat(GeneralStat.ticksWaitingForDeadCrops),
          died ? growth : 0,
        );
        sawDeath |= died;
        sawGrown |= !died;
      }
      expect(sawGrown && sawDeath, isTrue);
    });
  });
}
