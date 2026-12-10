import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  Item potion(String id) => testItems.byId(MelvorId('melvorF:$id'));

  GlobalState drinking(Item item) => GlobalState.test(
    testRegistries,
    inventory: Inventory.fromItems(testItems, [ItemStack(item, count: 2)]),
  ).selectPotion(Skill.combat.id, item.id);

  // Charges spent from the bottle in use, which starts full.
  int chargesUsed(GlobalState state) {
    final potion = state.selectedPotionForSkill(Skill.combat.id);
    if (potion == null) return 0;
    return state.potionDisplayCharges(potion) -
        state.potionChargesLeftForSkill(Skill.combat.id);
  }

  /// [state] after one combat event of [event] (`consumeChargeForAction`).
  GlobalState after(
    GlobalState state,
    ConsumesOnType event, {
    bool herbSeedDrop = false,
  }) {
    final builder = StateUpdateBuilder(state)
      ..consumeCombatPotionCharge(event, Random(0), herbSeedDrop: herbSeedDrop);
    return builder.build();
  }

  // potionManager.js: each active potion spends a charge on its own
  // consumesOn events.
  test('a combat potion spends charges only on its event', () {
    final state = drinking(potion('Melee_Accuracy_Potion_I'));
    expect(chargesUsed(after(state, ConsumesOnType.playerAttack)), 1);
    expect(chargesUsed(after(state, ConsumesOnType.enemyAttack)), 0);
  });

  test('each combat event spends the potion that listens for it', () {
    for (final (id, event) in [
      ('Melee_Evasion_Potion_I', ConsumesOnType.enemyAttack),
      ('Regeneration_Potion_I', ConsumesOnType.playerHitpointRegeneration),
      ('Divine_Potion_I', ConsumesOnType.prayerPointConsumption),
      ('Famished_Potion_I', ConsumesOnType.foodEaten),
    ]) {
      expect(chargesUsed(after(drinking(potion(id)), event)), 1, reason: id);
    }
  });

  // gameEvents.js MonsterDropEventMatcher: herbSeed narrows to herb seeds.
  test('the Lucky Herb Potion spends only on herb seed drops', () {
    final state = drinking(potion('Lucky_Herb_Potion_I'));
    expect(chargesUsed(after(state, ConsumesOnType.monsterDrop)), 0);
    expect(
      chargesUsed(after(state, ConsumesOnType.monsterDrop, herbSeedDrop: true)),
      1,
    );
  });

  test("a fight spends the Combat potion on the player's attacks", () {
    final strength = potion('Melee_Strength_Potion_I');
    final state = drinking(
      strength,
    ).startAction(testRegistries.combatAction('Cow'), random: Random(0));
    final builder = StateUpdateBuilder(state);
    consumeTicks(builder, 200, random: Random(0));
    final fought = builder.build();
    expect(chargesUsed(fought), greaterThan(0));
  });

  // #647: Player.eatFood fires FoodEaten on every eat, by hand too.
  test('eating from the food button spends a Famished Potion charge', () {
    final shrimp = testItems.byName('Shrimp');
    final state = drinking(potion('Famished_Potion_I')).copyWith(
      equipment: Equipment(
        foodSlots: [ItemStack(shrimp, count: 5), null, null],
        selectedFoodSlot: 0,
      ),
      health: const HealthState(lostHp: 5),
    );
    expect(chargesUsed(state.eatSelectedFood(Random(0))!), 1);
  });
}
