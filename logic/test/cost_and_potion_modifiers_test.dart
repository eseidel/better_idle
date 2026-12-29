import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/modifier_rewards.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

class _FixedRandom implements Random {
  @override
  double nextDouble() => 0;

  @override
  int nextInt(int max) => 0;

  @override
  bool nextBool() => false;
}

void main() {
  setUpAll(loadTestRegistries);

  const a = MelvorId('test:A');
  const b = MelvorId('test:B');

  // Melvor (`Skill.modifyItemCost`): quantity * (1 - reduction / 100),
  // rounded up, never below 1, reduction at most 80%.
  group('applySkillCostReduction', () {
    test('rounds up and keeps at least one', () {
      expect(applySkillCostReduction({a: 10, b: 1}, 25), {a: 8, b: 1});
    });

    test('caps the reduction at 80%', () {
      expect(applySkillCostReduction({a: 10}, 95), {a: 2});
    });

    test('does nothing without a reduction', () {
      final inputs = {a: 10};
      expect(applySkillCostReduction(inputs, 0), inputs);
    });
  });

  group('skillCostReduction', () {
    test("lowers the inputs of the skill's actions", () {
      final bar = testRegistries.smithingAction('Iron Bar');
      final plain = GlobalState.test(testRegistries).effectiveInputs(bar);
      final reduced = GlobalState.test(
        testRegistries,
        equipment: ringWithModifier(
          'skillCostReduction',
          50,
          scope: ModifierScope(skillId: Skill.smithing.id),
        ),
      ).effectiveInputs(bar);
      for (final entry in plain.entries) {
        expect(reduced[entry.key], max(1, (entry.value / 2).ceil()));
      }
      expect(reduced.values.fold<int>(0, (x, y) => x + y), lessThan(8));
    });

    test('ignores other skills', () {
      final bar = testRegistries.smithingAction('Iron Bar');
      final state = GlobalState.test(
        testRegistries,
        equipment: ringWithModifier(
          'skillCostReduction',
          50,
          scope: ModifierScope(skillId: Skill.crafting.id),
        ),
      );
      expect(
        state.effectiveInputs(bar),
        GlobalState.test(testRegistries).effectiveInputs(bar),
      );
    });
  });

  // Melvor (`Herblore.actionRewards`): a chance for another potion of a random
  // tier of the recipe.
  group('randomHerblorePotionChance', () {
    int potionsAfter(Equipment equipment, {int brewed = 1}) {
      final recipe = testRegistries.herbloreAction('Melee Strength Potion');
      final state = GlobalState.test(testRegistries, equipment: equipment);
      final builder = StateUpdateBuilder(state);
      rollModifierRewards(
        builder,
        recipe,
        state.createActionModifierProvider(
          recipe,
          conditionContext: ConditionContext.empty,
          consumesOnType: null,
        ),
        _FixedRandom(),
        primaryQuantity: brewed,
      );
      return [
        for (final id in recipe.potionIds)
          builder.state.inventory.countById(id),
      ].fold(0, (x, y) => x + y);
    }

    test('gives a potion of the recipe', () {
      expect(
        potionsAfter(
          ringWithModifier(
            'randomHerblorePotionChance',
            100,
            scope: ModifierScope(skillId: Skill.herblore.id),
          ),
        ),
        1,
      );
    });

    test('gives as many as the brew did', () {
      expect(
        potionsAfter(
          ringWithModifier('randomHerblorePotionChance', 100),
          brewed: 4,
        ),
        4,
      );
    });

    test('gives nothing without the modifier', () {
      expect(potionsAfter(const Equipment.empty()), 0);
    });
  });
}
