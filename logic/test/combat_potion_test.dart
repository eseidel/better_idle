// cspell:words fishermans
import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  Item potion(String id) => testItems.byId(MelvorId(id));

  GlobalState holding(Item item, Skill skill) => GlobalState.test(
    testRegistries,
    inventory: Inventory.fromItems(testItems, [ItemStack(item, count: 1)]),
  ).selectPotion(skill.id, item.id);

  // potionManager.js computeProvidedStats: every active potion's modifiers
  // go to the player, so a Combat potion applies in a fight.
  test('a combat potion applies to the fight', () {
    final melee = potion('melvorF:Melee_Accuracy_Potion_I');
    expect(melee.potionAction, Skill.combat.id);
    final modifiers = holding(
      melee,
      Skill.combat,
    ).createCombatModifierProvider(conditionContext: ConditionContext.empty);
    expect(modifiers.getModifier('meleeAccuracyRating'), 8);
  });

  test("a skill potion's scoped modifiers stay with its skill", () {
    final fishermans = potion('melvorF:Fishermans_Potion_I');
    final state = holding(fishermans, Skill.fishing);
    final fishing = testRegistries.fishing.actions.first;
    final woodcutting = testRegistries.woodcutting.actions.first;
    ModifierProvider provider(SkillAction action) =>
        state.createActionModifierProvider(
          action,
          conditionContext: ConditionContext.empty,
          consumesOnType: null,
        );
    expect(
      provider(fishing).skillItemDoublingChance(
        skillId: Skill.fishing.id,
        actionId: fishing.id.localId,
        categoryId: null,
      ),
      3,
    );
    expect(
      provider(woodcutting).skillItemDoublingChance(
        skillId: Skill.woodcutting.id,
        actionId: woodcutting.id.localId,
        categoryId: null,
      ),
      0,
    );
  });

  test('a fight drinks Combat potions', () {
    final state = GlobalState.test(
      testRegistries,
    ).startAction(testRegistries.combatAction('Cow'), random: Random(0));
    expect(state.potionSkill(), Skill.combat);
    expect(GlobalState.test(testRegistries).potionSkill(), isNull);
  });
}
