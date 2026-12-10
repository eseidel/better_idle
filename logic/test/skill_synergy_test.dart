import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'synergy_test_helper.dart';
import 'test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  ModifierProvider providerFor(GlobalState state, SkillAction action) =>
      state.createActionModifierProvider(
        action,
        conditionContext: ConditionContext.empty,
        consumesOnType: null,
      );

  // Summoning synergies carry a consumesOn list naming the skill actions they
  // trigger on. While one is active, its modifiers apply to those actions.
  group('summoning synergies in skill actions', () {
    test('an active synergy applies to an action of its skill', () {
      final synergy = synergyWithModifier('miningBarChance');
      final copper = testRegistries.miningAction('Copper');
      final plain = GlobalState.test(testRegistries);
      final active = withSynergyActive(plain, synergy);

      expect(providerFor(plain, copper).miningBarChance, 0);
      expect(providerFor(active, copper).miningBarChance, greaterThan(0));
    });

    test('a synergy does not apply to a skill it does not trigger on', () {
      final synergy = synergyWithModifier('miningBarChance');
      final active = withSynergyActive(
        GlobalState.test(testRegistries),
        synergy,
      );
      final oak = testRegistries.woodcuttingAction('Oak Tree');

      expect(providerFor(active, oak).miningBarChance, 0);
    });

    test('category narrowing admits only matching recipes', () {
      // Pig + Monkey: dragonhide crafting only (CraftingAction with
      // categoryIDs [Dragonhide]).
      final synergy = synergyWithModifier('flatCraftingDragonhideCost');
      final active = withSynergyActive(
        GlobalState.test(testRegistries),
        synergy,
      );
      final crafting = testRegistries.actionsForSkill(Skill.crafting);
      final dragonhide = crafting.firstWhere(
        (a) => a.categoryId?.name == 'Dragonhide',
      );
      final other = crafting.firstWhere(
        (a) => a.categoryId?.name != 'Dragonhide',
      );

      expect(
        providerFor(active, dragonhide).flatCraftingDragonhideCost,
        lessThan(0),
      );
      expect(providerFor(active, other).flatCraftingDragonhideCost, 0);
    });
  });
}
