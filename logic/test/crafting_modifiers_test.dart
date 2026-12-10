import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'synergy_test_helper.dart';
import 'test_helper.dart';

void main() {
  late CraftingAction dragonhideRecipe;
  late CraftingAction leatherRecipe;
  late SummoningSynergy pigMonkey;

  setUpAll(() async {
    await loadTestRegistries();
    final crafting = testRegistries.crafting.actions;
    dragonhideRecipe = crafting.firstWhere(
      (a) =>
          a.categoryId == dragonhideCategory &&
          a.recipe.inputs.values.any((count) => count > 1),
    );
    leatherRecipe = crafting.firstWhere(
      (a) => a.categoryId != dragonhideCategory && a.recipe.inputs.length == 1,
    );
    pigMonkey = synergyWithModifier('flatCraftingDragonhideCost');
  });

  test('every recipe takes Crafting.baseInterval, 3 seconds', () {
    for (final action in testRegistries.crafting.actions) {
      expect(
        action.minDuration,
        const Duration(seconds: 3),
        reason: action.name,
      );
    }
  });

  Inventory inventoryFor(Map<MelvorId, int> inputs) =>
      Inventory.fromItems(testItems, [
        for (final entry in inputs.entries)
          ItemStack(testItems.byId(entry.key), count: entry.value),
      ]);

  GlobalState stateWith(Map<MelvorId, int> inputs, {required bool synergy}) {
    final state = GlobalState.test(
      testRegistries,
      inventory: inventoryFor(inputs),
      skillStates: const {
        Skill.crafting: SkillState(xp: 1000000, masteryPoolXp: 0),
      },
    );
    return synergy ? withSynergyActive(state, pigMonkey) : state;
  }

  // Melvor (crafting.js getFlatCostReduction, skill.js modifyItemCost): the
  // Pig + Monkey synergy's flatCraftingDragonhideCost of -1 takes one off each
  // input of a dragonhide recipe, never below 1.
  group('applyDragonhideCostModifier', () {
    const hide = MelvorId('melvorF:Green_Dragonhide');
    const thread = MelvorId('melvorD:Thread');

    test('lowers each cost by the modifier', () {
      expect(applyDragonhideCostModifier({hide: 4, thread: 5}, -1), {
        hide: 3,
        thread: 4,
      });
    });

    test('never goes below 1', () {
      expect(applyDragonhideCostModifier({hide: 1}, -1), {hide: 1});
      expect(applyDragonhideCostModifier({hide: 2}, -5), {hide: 1});
    });

    test('leaves costs alone without a modifier', () {
      final inputs = {hide: 4};
      expect(applyDragonhideCostModifier(inputs, 0), same(inputs));
    });
  });

  group('flatCraftingDragonhideCost', () {
    test('dragonhide recipes cost one less of each input with the synergy', () {
      final plain = stateWith(dragonhideRecipe.recipe.inputs, synergy: false);
      final boosted = stateWith(dragonhideRecipe.recipe.inputs, synergy: true);

      expect(
        plain.effectiveInputs(dragonhideRecipe),
        dragonhideRecipe.recipe.inputs,
      );
      expect(boosted.effectiveInputs(dragonhideRecipe), {
        for (final entry in dragonhideRecipe.recipe.inputs.entries)
          entry.key: max(1, entry.value - 1),
      });
    });

    test('other recipes are unaffected by the synergy', () {
      final boosted = stateWith(leatherRecipe.recipe.inputs, synergy: true);
      expect(
        boosted.effectiveInputs(leatherRecipe),
        leatherRecipe.recipe.inputs,
      );
    });

    test('crafting consumes the reduced inputs', () {
      final reduced = {
        for (final entry in dragonhideRecipe.recipe.inputs.entries)
          entry.key: max(1, entry.value - 1),
      };
      // Exactly the reduced amounts: only the synergy makes this craftable.
      expect(
        stateWith(reduced, synergy: false).canStartAction(dragonhideRecipe),
        isFalse,
      );

      var state = stateWith(reduced, synergy: true);
      expect(state.canStartAction(dragonhideRecipe), isTrue);

      final random = Random(0);
      state = state.startAction(dragonhideRecipe, random: random);
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 100, random: random);
      final after = builder.state;
      for (final id in reduced.keys) {
        expect(after.inventory.countById(id), lessThan(reduced[id]!));
      }
      expect(
        after.inventory.countById(dragonhideRecipe.productId),
        greaterThan(0),
      );
    });
  });

  // Crafting.actionRewards: craftingEnchantedUrnChance swaps a crafted urn
  // for its enchanted version, in the same quantity.
  group('craftingEnchantedUrnChance', () {
    late CraftingAction smallUrn;
    setUpAll(() {
      smallUrn = testRegistries.crafting.actions.firstWhere(
        (a) => a.productId == const MelvorId('melvorF:Small_Urn'),
      );
    });

    int count(StateUpdateBuilder builder, String id) =>
        builder.state.inventory.countOfItem(testItems.byId(MelvorId(id)));

    test('a 100% chance enchants the urn', () {
      final builder = StateUpdateBuilder(GlobalState.test(testRegistries));
      rollAndCollectDrops(
        builder,
        smallUrn,
        StubModifierProvider({'craftingEnchantedUrnChance': 100}),
        Random(0),
        const NoSelectedRecipe(),
      );
      expect(count(builder, 'melvorF:Small_Urn'), 0);
      expect(count(builder, 'melvorF:Small_Urn_Enchanted'), 1);
    });

    test('other products are never swapped', () {
      final builder = StateUpdateBuilder(GlobalState.test(testRegistries));
      rollAndCollectDrops(
        builder,
        leatherRecipe,
        StubModifierProvider({'craftingEnchantedUrnChance': 100}),
        Random(0),
        const NoSelectedRecipe(),
      );
      expect(
        builder.state.inventory.countOfItem(
          testItems.byId(leatherRecipe.productId),
        ),
        1,
      );
    });
  });

  // Crafting.recipeRewards: crafting30CurrencyGainChance also pays 30% of the
  // product's sale price.
  group('crafting30CurrencyGainChance', () {
    int gold(Map<String, num> modifiers) {
      final builder = StateUpdateBuilder(GlobalState.test(testRegistries));
      rollAndCollectDrops(
        builder,
        leatherRecipe,
        StubModifierProvider(modifiers),
        Random(0),
        const NoSelectedRecipe(),
      );
      return builder.state.gp;
    }

    test('pays 30% of the sale price on a successful roll', () {
      final price = testItems.byId(leatherRecipe.productId).sellsFor;
      expect(
        gold({'crafting30CurrencyGainChance': 100}) - gold({}),
        (price * 0.3).floor(),
      );
    });

    test('pays nothing without the modifier', () {
      expect(gold({}), 0);
    });
  });
}
