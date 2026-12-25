import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  GlobalState holding(Map<MelvorId, int> items, {int gp = 0}) =>
      GlobalState.test(
        testRegistries,
        gp: gp,
        inventory: Inventory.fromItems(testItems, [
          for (final MapEntry(key: id, value: count) in items.entries)
            ItemStack(testItems.byId(id), count: count),
        ]),
      );

  test('counts products, not actions, for each alternative recipe', () {
    final shafts = testRegistries.fletching.actions.firstWhere(
      (a) => a.name == 'Arrow Shafts',
    );
    final second = shafts.recipe.alternatives![1];
    final state = holding(second.inputs.map((id, n) => MapEntry(id, n * 3)));
    final perAction = state.displayOutputs(shafts, recipeIndex: 1).values.first;
    expect(
      perAction,
      shafts.recipe.outputs.values.first * second.quantityMultiplier,
    );
    expect(state.maxProducible(shafts, recipeIndex: 1), 3 * perAction);
    // The selected recipe is still the first, which nothing is held for.
    expect(state.maxProducible(shafts), 0);
  });

  test('the scarcest summoning material is the limit', () {
    final familiar = testRegistries.summoning.actions.firstWhere(
      (a) =>
          (a.recipe.alternatives?.length ?? 0) > 1 &&
          a.recipe.currencyCosts.isEmpty,
    );
    final costs = GlobalState.test(
      testRegistries,
    ).effectiveInputs(familiar, recipeIndex: 1);
    final scarce = costs.keys.last;
    final state = holding({
      for (final MapEntry(key: id, value: n) in costs.entries)
        id: id == scarce ? n * 2 : n * 10,
    });
    expect(
      state.maxProducible(familiar, recipeIndex: 1),
      2 * familiar.recipe.outputs.values.first,
    );
  });

  test('is null for an action that consumes nothing', () {
    final tree = testRegistries.woodcutting.actions.first;
    expect(holding({}).maxProducible(tree), isNull);
  });
}
