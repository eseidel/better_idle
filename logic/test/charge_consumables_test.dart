// Consumables spent by using potions and runes rather than by an action:
// Alchemist's Bags (PotionManager raises potionUsed and chargeUsed) and
// Wizard's Scrolls (Player.consumeRunes and AltMagic.action raise runesUsed).
import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  Item item(String name) => testItems.byName(name);

  GlobalState wearing(String consumable, List<ItemStack> bank) =>
      GlobalState.test(
        testRegistries,
        inventory: Inventory.fromItems(testItems, bank),
        equipment: const Equipment.empty()
            .equipStackedItem(item(consumable), EquipmentSlot.consumable, 50)
            .$1,
      );

  int left(GlobalState state) =>
      state.equipment.summonCounts[EquipmentSlot.consumable] ?? 0;

  Item potion() => testItems.byId(MelvorId('melvorF:Melee_Accuracy_Potion_I'));

  GlobalState attackedOnce(GlobalState state) {
    final builder = StateUpdateBuilder(state)
      ..consumeCombatPotionCharge(ConsumesOnType.playerAttack, Random(0));
    return builder.build();
  }

  test("Alchemist's Bag is spent by drinking and by each charge", () {
    final before = wearing("Alchemist's Bag", [ItemStack(potion(), count: 2)]);
    final drank = before.selectPotion(Skill.combat.id, potion().id);
    expect(left(drank), 49);
    expect(left(attackedOnce(drank)), 48);
  });

  test("Alchemist's Bag II is spent by charges only", () {
    final before = wearing("Alchemist's Bag II", [
      ItemStack(potion(), count: 2),
    ]);
    final drank = before.selectPotion(Skill.combat.id, potion().id);
    expect(left(drank), 50);
    expect(left(attackedOnce(drank)), 49);
  });

  test('a bag is spent though the charge is preserved', () {
    final drank = wearing("Alchemist's Bag II", [
      ItemStack(potion(), count: 2),
    ]).selectPotion(Skill.combat.id, potion().id);
    // A roll of 0 preserves the charge (15% from the bag itself).
    final (after, _) = drank.spendCombatPotionCharge(
      ConsumesOnType.playerAttack,
      const _ZeroRandom(),
    );
    expect(
      after.potionChargesLeftForSkill(Skill.combat.id),
      drank.potionChargesLeftForSkill(Skill.combat.id),
    );
    expect(left(after), 49);
  });

  test("Wizard's Scroll is spent by a cast, preserved or not", () {
    final state = wearing("Wizard's Scroll", const []);
    for (final random in [const _ZeroRandom(), Random(0)]) {
      final builder = StateUpdateBuilder(state)
        ..runesUsed(
          state.createGlobalModifierProvider(
            conditionContext: ConditionContext.empty,
          ),
          random,
        );
      expect(left(builder.build()), 49);
    }
  });

  test("Wizard's Scroll is spent by combat spells", () {
    const windStrike = MelvorId('melvorD:WindStrike');
    final spell = testRegistries.spells.attackSpell(windStrike)!;
    final state = wearing("Wizard's Scroll", const []);
    final fighting = GlobalState.test(
      testRegistries,
      attackStyle: AttackStyle.standard,
      equipment: armedFor(AttackStyle.standard, state.equipment),
      inventory: Inventory.fromItems(testItems, [
        for (final rune in spell.runes.keys)
          ItemStack(testItems.byId(rune), count: 1000),
      ]),
    ).startAction(testRegistries.combatAction('Cow'), random: Random(0));
    final builder = StateUpdateBuilder(fighting);
    consumeTicks(builder, 100, random: Random(0));
    expect(left(builder.build()), lessThan(50));
  });
}

class _ZeroRandom implements Random {
  const _ZeroRandom();
  @override
  bool nextBool() => false;
  @override
  double nextDouble() => 0;
  @override
  int nextInt(int max) => 0;
}
