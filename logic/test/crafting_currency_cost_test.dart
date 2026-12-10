import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

// Melvor (artisanSkill.js getRecipeCosts, skill.js CraftingSkill.action): a
// recipe's currencyCosts join its item costs. The action needs both to start,
// consumes both together, and a preservation roll keeps both.
void main() {
  late CraftingAction moneysack;
  late Item basicBag;

  setUpAll(() async {
    await loadTestRegistries();
    moneysack = testRegistries.crafting.byId(
      const MelvorId('melvorF:Thiefs_Moneysack'),
    )!;
    basicBag = testItems.byId(const MelvorId('melvorF:Basic_Bag'));
  });

  GlobalState stateWith({
    required int bags,
    required int gp,
    int masteryLevel = 1,
  }) => GlobalState.test(
    testRegistries,
    inventory: Inventory.fromItems(testItems, [
      ItemStack(basicBag, count: bags),
    ]),
    gp: gp,
    skillStates: {
      Skill.crafting: SkillState(xp: startXpForLevel(99), masteryPoolXp: 0),
    },
    actionStates: {
      moneysack.id: ActionState(masteryXp: startXpForLevel(masteryLevel)),
    },
  );

  test("Thief's Moneysack costs 50 GP per craft", () {
    expect(moneysack.recipe.currencyCosts.gpCost, 50);
  });

  test('cannot start without the GP', () {
    final broke = stateWith(bags: 10, gp: 49);
    expect(broke.canStartAction(moneysack), isFalse);
    expect(broke.cannotStartReason(moneysack), contains('50'));
    expect(stateWith(bags: 10, gp: 50).canStartAction(moneysack), isTrue);
  });

  test('a craft spends the GP with the bag', () {
    final builder = StateUpdateBuilder(stateWith(bags: 10, gp: 500));
    completeAction(builder, moneysack, random: Random(1));
    final after = builder.build();
    expect(after.gp, 450);
    expect(after.inventory.countOfItem(basicBag), 9);
  });

  test('preservation keeps the GP along with the bag', () {
    var state = stateWith(bags: 100, gp: 5000, masteryLevel: 99);
    final random = Random(42);
    for (var i = 0; i < 100; i++) {
      final builder = StateUpdateBuilder(state);
      completeAction(builder, moneysack, random: random);
      state = builder.build();
    }
    final bagsUsed = 100 - state.inventory.countOfItem(basicBag);
    expect(bagsUsed, lessThan(100), reason: 'mastery 99 preserves some');
    expect(5000 - state.gp, bagsUsed * 50);
  });
}
