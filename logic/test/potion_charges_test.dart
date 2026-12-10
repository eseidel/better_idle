import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

// Melvor potionManager.js: a potion spends a charge (consumeChargeForAction)
// whenever an event matching its `consumesOn` fires, whichever skill code
// raised it: CookingAction, ThievingAction, AgilityAction,
// FarmingHarvestAction, BonfireLit and the rest. The matcher's narrowing
// (actionIDs, categories, realms) applies, and preservation is capped at 80%.
void main() {
  setUpAll(loadTestRegistries);

  Item potion(String name) => testItems.byName(name);

  GlobalState withPotion(GlobalState state, Skill skill, Item potion) => state
      .copyWith(inventory: state.inventory.adding(ItemStack(potion, count: 2)))
      .selectPotion(skill.id, potion.id);

  GlobalState run(GlobalState state, int ticks) {
    final builder = StateUpdateBuilder(state);
    consumeTicks(builder, ticks, random: Random(0));
    return builder.build();
  }

  // Charges spent from the bottle in use, which starts full.
  int chargesUsed(GlobalState state, Skill skill) {
    final potion = state.selectedPotionForSkill(skill.id);
    if (potion == null) return 0;
    return state.potionDisplayCharges(potion) -
        state.potionChargesLeftForSkill(skill.id);
  }

  test('cooking spends a Generous Cook charge per cook', () {
    final shrimp = testRegistries.cookingAction('Shrimp');
    final raw = testItems.byName('Raw Shrimp');
    var state = withPotion(
      GlobalState.test(
        testRegistries,
        inventory: Inventory.fromItems(testItems, [ItemStack(raw, count: 50)]),
      ),
      Skill.cooking,
      potion('Generous Cook Potion I'),
    ).startAction(shrimp, random: Random(0));
    state = run(state, 5 * ticksFromDuration(shrimp.meanDuration));

    final cooks = state.statistics.skillStat(Skill.cooking, SkillStat.actions);
    expect(cooks, greaterThan(0));
    expect(chargesUsed(state, Skill.cooking), cooks);
  });

  test('thieving spends a Gentle Hands charge', () {
    final man = testRegistries.thievingAction('Man');
    var state = withPotion(
      GlobalState.empty(testRegistries),
      Skill.thieving,
      potion('Gentle Hands Potion I'),
    ).startAction(man, random: Random(0));
    state = run(state, 5 * ticksFromDuration(man.meanDuration));
    expect(chargesUsed(state, Skill.thieving), greaterThan(0));
  });

  test('an agility obstacle spends a Performance Enhancing charge', () {
    final obstacle = testRegistries.agility.obstacles.firstWhere(
      (o) => o.category == 0,
    );
    var state = GlobalState.empty(
      testRegistries,
    ).addCurrency(Currency.gp, obstacle.currencyCosts.gpCost);
    state = withPotion(
      state.buildAgilityObstacle(0, obstacle.id),
      Skill.agility,
      potion('Performance Enhancing Potion I'),
    );
    state = state.startAgilityCourse(random: Random(0), realm: Realm.melvor)!;
    final activity = state.activeActivity! as AgilityActivity;
    state = run(state, activity.totalTicks);
    expect(chargesUsed(state, Skill.agility), 1);
  });

  test('a harvest spends a Generous Harvest charge', () {
    final plotId = testRegistries.farming.initialPlots().first;
    final crop = testRegistries.farming.crops.first;
    final seed = testItems.byId(crop.seedId);
    var state = GlobalState.empty(testRegistries).copyWith(
      inventory: Inventory.fromItems(testItems, [
        ItemStack(seed, count: crop.seedCost),
      ]),
    );
    state = run(
      state.plantCrop(plotId, crop, Random(0)),
      crop.growthTicks + 10,
    );
    state = withPotion(
      state,
      Skill.farming,
      potion('Generous Harvest Potion I'),
    );

    final (harvested, _) = state.harvestCrop(plotId, Random(0));
    expect(chargesUsed(harvested, Skill.farming), 1);
  });

  test('lighting a bonfire spends a Controlled Heat charge', () {
    final burn = testRegistries.firemaking.actions.first;
    final state = withPotion(
      GlobalState.test(testRegistries),
      Skill.firemaking,
      potion('Controlled Heat Potion I'),
    );
    // Controlled Heat makes bonfires free, so no logs are needed.
    final lit = state.startBonfire(burn, Random(0));
    expect(lit.bonfire.isActive, isTrue);
    expect(chargesUsed(lit, Skill.firemaking), 1);
  });

  test('Seeing Gold spends charges on Silver Bars only', () {
    final bronze = testRegistries.smithingAction('Bronze Bar');
    final silver = testRegistries.smithingAction('Silver Bar');
    GlobalState smelt(SkillAction bar) {
      final inputs = [
        for (final entry in bar.recipe.inputs.entries)
          ItemStack(testItems.byId(entry.key), count: entry.value),
      ];
      final state = withPotion(
        GlobalState.test(
          testRegistries,
          inventory: Inventory.fromItems(testItems, inputs),
        ),
        Skill.smithing,
        potion('Seeing Gold Potion I'),
      );
      final builder = StateUpdateBuilder(state);
      completeAction(builder, bar, random: Random(0));
      return builder.build();
    }

    expect(chargesUsed(smelt(bronze), Skill.smithing), 0);
    expect(chargesUsed(smelt(silver), Skill.smithing), 1);
  });

  test('charge preservation is capped at 80%', () {
    final tree = testRegistries.woodcutting.actions.first;
    var state = withPotion(
      GlobalState.test(
        testRegistries,
        equipment: ringWithModifier('potionChargePreservationChance', 100),
      ),
      Skill.woodcutting,
      potion('Bird Nest Potion I'),
    );
    final random = Random(3);
    for (var i = 0; i < 50; i++) {
      final builder = StateUpdateBuilder(state);
      completeAction(builder, tree, random: random);
      state = builder.build();
    }
    // At 100% (uncapped) no charge would ever go.
    expect(chargesUsed(state, Skill.woodcutting), greaterThan(0));
  });
}
